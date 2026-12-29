#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"
#include "/lib/materials/block_ids.glsl"
#define AMBER_GALACTIC_SKY
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/ssr.glsl"
#include "/lib/lighting/water.glsl"

uniform sampler2D gtexture;
uniform sampler2D colortex7;  // Pre-water fully lit opaque HDR snapshot
uniform sampler2D colortex11; // Pre-baked seamless Voronoi caustics LUT (.a)
uniform sampler2D depthtex1;  // Opaque-only depth behind translucent surface

uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform float viewWidth;
uniform float viewHeight;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform int frameCounter;
uniform int isEyeInWater;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vViewPos;
in vec3 vFeetPos;
in vec3 vGeoNormalWorld;
flat in int vMatId;

#if SOLIS_RADIANCE > 0 && !defined(DIMENSION_NETHER) && !defined(DIMENSION_END)
uniform sampler2D shadowtex1;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform vec3 shadowLightPosition;

// Local sunlight reflected by water, ice and glass is occluded by opaque
// geometry even when the interpolated skylight is still close to 1.0.
// shadowtex1 excludes the translucent receiver, avoiding self-shadowing.
float solisGlintVisibility(vec3 p, vec3 lightDir) {
    vec3 activeLight = mat3(gbufferModelViewInverse) * shadowLightPosition;
    float d2 = dot(p,p);
    if (d2 >= shadowDistance*shadowDistance || dot(activeLight,lightDir) <= 0.0) return 1.0;
    vec3 sc = (shadowProjection * (shadowModelView * vec4(p,1.0))).xyz;
    float distortion = getShadowDistortFactor(sc.xy);
    vec3 uvz = distortShadowClip(sc)*0.5 + 0.5;
    if (any(lessThanEqual(uvz,vec3(0.002))) || any(greaterThanEqual(uvz,vec3(0.998)))) return 1.0;
    vec2 size = vec2(textureSize(shadowtex1,0));
    if (any(lessThan(size, vec2(2.0)))) return 1.0;
    vec2 pixel = clamp(uvz.xy * size - 0.5, vec2(0.0), size - 1.0);
    ivec2 q = min(ivec2(floor(pixel)), ivec2(size) - 2);
    vec2 f = pixel - vec2(q);
    float z = uvz.z - 0.00068 * distortion;
    vec4 taps = vec4(texelFetch(shadowtex1,q,0).r,
                     texelFetch(shadowtex1,q+ivec2(1,0),0).r,
                     texelFetch(shadowtex1,q+ivec2(0,1),0).r,
                     texelFetch(shadowtex1,q+ivec2(1,1),0).r);
    vec4 lit = step(vec4(z), taps);
    float visible = mix(mix(lit.x,lit.y,f.x),mix(lit.z,lit.w,f.x),f.y);
    return mix(visible,1.0,smoothstep(0.74,0.95,d2/(shadowDistance*shadowDistance)));
}
#endif

#if defined(DIMENSION_OVERWORLD) && VOLUMETRIC_CLOUDS > 0
uniform sampler2D colortex6;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 previousCameraPosition;

// Read cloud transmission along the reflected direction. Use the weather
// field beyond the screen and at disocclusions, never a terrain history texel.
float reflectedCloudAccess(vec3 ray) {
    float range = max(792.0 - cameraPosition.y,0.) / max(ray.y,0.045);
    vec2 xz = cameraPosition.xz * 1.45 + ray.xz * range + vec2(8.5,-3.4)*frameTimeCounter;
    float weather = textureLod(colortex11,xz*0.000076,0.).r;
    float fallback = 1. - .66*smoothstep(.43,.84,weather)
                        * (1.-smoothstep(480.,1100.,cameraPosition.y));
    vec4 clip = gbufferPreviousProjection * vec4(mat3(gbufferPreviousModelView)*ray,0.);
    if (clip.w <= .001 || frameCounter <= 4 || distance(cameraPosition,previousCameraPosition)>=32.)
        return fallback;
    vec2 q = clip.xy/clip.w*.5+.5;
    vec2 border = min(q,1.-q);
    float edge = smoothstep(.004,.08,min(border.x,border.y));
    if (edge <= 0.) return fallback;
    float through = textureLod(colortex6,q,0.).a;
    if (!(through >= 0. && through <= 1.)) return fallback;
    return mix(fallback,through,edge);
}
#endif

// Atmosphere must see the light at the visible surface, not at the
// opaque terrain behind it. On open water that can be a dark seabed.
/* RENDERTARGETS: 0,4 */
layout(location = 1) out vec4 outSurfaceData;
layout(location = 0) out vec4 outColor;

void main() {
    outSurfaceData = vec4(vLmCoord, encodeMatId(vMatId), 0.0);
    vec2 screenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    vec3 worldPos = vFeetPos + cameraPosition;
    vec3 V = safeNormalize(-vFeetPos);
    vec3 sunDir = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);

    // =========================================================================
    // Case 1: Realistic Water (5-Octave Waves + Caustics + High-Range SSR +
    //         Snell's Window & Underwater Total Internal Reflection!)
    // =========================================================================
    if (vMatId == MAT_WATER) {
        vec3 N = computeWaterNormal(worldPos, vGeoNormalWorld, frameTimeCounter, rainStrength, length(vFeetPos));
        if (dot(N, V) < 0.0) N = -N;
        // --- Branch 1A: Underwater looking UP through water surface (Snell's Window + Total Internal Reflection) ---
        if (isEyeInWater == 1) {
            float NdotV = max(dot(N, V), 0.01);
            // Critical angle for water->air (n=1.333): cos(theta_c) = 0.661 (~48.6 deg)
            float snellWindow = smoothstep(0.58, 0.72, NdotV);

            // Refracted sky & clouds visible inside Snell's Window
            vec3 throughSky = vec3(0.0);
            if (snellWindow > 0.0) {
                vec3 refractDir = refract(-V, N, 1.333);
                if (dot(refractDir, refractDir) < 1e-4) refractDir = vec3(0.0, 1.0, 0.0);
                vec3 skyAbove = evaluateOverworldSky(refractDir, sunDir, moonDir, rainStrength, frameTimeCounter, true);
                // Bright shimmering sun ripples through Snell's window
                vec3 Hup = safeNormalize(V + sunDir);
                float transSparkle = pow(saturate(dot(N, Hup)), 64.0) * 1.8;
                throughSky = (skyAbove + getSunIrradiance(sunDir, rainStrength) * transSparkle) * smoothstep(0.0,0.45,vLmCoord.y);
            }

            // Total Internal Reflection (水下全反射) outside Snell's Window mirroring underwater terrain!
            vec3 R = reflect(-V, N);
            vec3 viewReflDir = safeNormalize(mat3(gbufferModelView) * R);
            vec3 deepFallback = mix(vec3(0.008, 0.032, 0.058), vec3(0.035, 0.195, 0.275), smoothstep(-0.1, 0.25, sunDir.y));
            vec3 tirColor = deepFallback;
            #if WATER_SSR == 1
                vec3 faceGeoN = (dot(vGeoNormalWorld, V) < 0.0) ? -vGeoNormalWorld : vGeoNormalWorld;
                vec3 viewGeoN = safeNormalize(mat3(gbufferModelView) * faceGeoN);
                if (snellWindow < 1.0) {
                    vec4 underSSR = traceScreenSpaceReflection(colortex7, depthtex1, vViewPos, viewReflDir, viewGeoN, gbufferProjection, gbufferProjectionInverse, gl_FragCoord.xy, frameCounter, 0.03);
                    tirColor = mix(deepFallback, underSSR.rgb * 1.15, underSSR.a);
                }
            #endif

            vec3 finalUnderSurface = mix(tirColor, throughSky, snellWindow);
            outColor = vec4(max(finalUnderSurface, vec3(0.0)), 1.0);
            return;
        }

        vec3 Nview = safeNormalize(mat3(gbufferModelView) * N);

        float opaqueDepth = texture(depthtex1, screenUV).r;
        vec3 opaqueView = screenToView(vec3(screenUV, opaqueDepth), gbufferProjectionInverse);
        float rawWaterDepth = max(length(opaqueView) - length(vViewPos), 0.05);

        // --- Branch 1B: Above water looking down/across water ---
        // Bend towards the submerged surface. Translating every UV by
        // the upward screen normal stretched the path cap down the wall.
        // A bounded projection keeps the footprint tied to the water column.
        float reach = rawWaterDepth / (max(-vViewPos.z, 0.1) + rawWaterDepth);
        vec2 slope = Nview.xy + (vViewPos.xy / max(-vViewPos.z, 0.1)) * Nview.z;
        // The smooth interface shifts the whole bed. Limit this bulk shift
        // in close shallow views, preserving the animated normal residual.
        vec3 face = mat3(gbufferModelView) * vGeoNormalWorld;
        float nearBed = 1.0 - smoothstep(1.0, 3.0, rawWaterDepth);
        nearBed *= (1.0 - smoothstep(3.0, 8.0, -vViewPos.z)) * smoothstep(0.8, 0.98, vGeoNormalWorld.y);
        slope -= (0.82 * nearBed) * (face.xy + (vViewPos.xy / max(-vViewPos.z, 0.1)) * face.z);
        vec2 lens = vec2(gbufferProjection[0].x,gbufferProjection[1].y);
        vec2 refractOffset = -slope * lens * min(0.029, 0.068*reach)
                           * float(WATER_WAVE_STRENGTH);
        // Limit displacement per axis before the viewport boundary to avoid edge streaks.
        vec2 border = min(screenUV, 1.0-screenUV);
        vec2 shift = refractOffset * (border / (border + abs(refractOffset)));
        vec2 refractUV = screenUV + shift;
        float refrDepth = textureLod(depthtex1, refractUV, 0.0).r;
        // A hard reset to the unrefracted UV duplicates the submerged bank.
        // Find the first foreground silhouette and ease the bend into it.
        float guardDepth = textureLod(depthtex1, clamp(screenUV + 5.0 * shift, vec2(0.0), vec2(1.0)), 0.0).r;
        if (min(refrDepth, guardDepth) <= gl_FragCoord.z) {
            float lo = 0.0;
            float hi = refrDepth <= gl_FragCoord.z ? 1.0 : 5.0;
            for (int i = 0; i < 6; ++i) {
                float mid = 0.5 * (lo + hi);
                vec2 probe = clamp(screenUV + mid * shift, vec2(0.0), vec2(1.0));
                if (textureLod(depthtex1, probe, 0.0).r > gl_FragCoord.z) lo = mid;
                else hi = mid;
            }
            refractUV = screenUV + shift * smoothstep(0.0, 5.0, lo);
            refrDepth = textureLod(depthtex1, refractUV, 0.0).r;
        }
        vec3 refrView = screenToView(vec3(refractUV, refrDepth), gbufferProjectionInverse);
        vec3 bedFeet = viewToFeet(refrView, gbufferModelViewInverse);
        // A nearer object or a point above the water plane is not a valid bed.
        if (refrDepth <= gl_FragCoord.z || bedFeet.y > vFeetPos.y + 0.015) {
            refractUV = screenUV;
            refrView = opaqueView;
            bedFeet = viewToFeet(opaqueView, gbufferModelViewInverse);
        }
        float waterDepth = max(length(refrView - vViewPos), 0.05);
        vec3 bedWorldPos = bedFeet + cameraPosition;

        vec3 bgColor = texture(colortex7, refractUV).rgb;

        // Sharp luminous Voronoi riverbed caustics + subtle volumetric water glow
        #if !defined(DIMENSION_NETHER) && !defined(DIMENSION_END)
            float caustics = computeWaterCausticsFast(colortex11, bedWorldPos, sunDir, frameTimeCounter);
            vec3 sunRad = getSunIrradiance(sunDir, rainStrength);
            float causticFade = smoothstep(0.03, 0.72, vFeetPos.y - bedFeet.y) * exp(-waterDepth * 0.14) * pow2(vLmCoord.y);
            bgColor += bgColor * sunRad * (caustics * causticFade * 0.65);
        #endif

        // Vivid turquoise Beer-Lambert absorption
        vec3 transmittance = computeWaterTransmittance(waterDepth);
        #if defined(DIMENSION_NETHER)
            vec3 waterScatter = vec3(0.18, 0.05, 0.03);
        #elif defined(DIMENSION_END)
            vec3 waterScatter = vec3(0.04, 0.03, 0.10);
        #else
            float dayWeight = smoothstep(-0.025, 0.53, sunDir.y);
            vec3 waterScatter = mix(vec3(0.002, 0.006, 0.012), vec3(0.017, 0.096, 0.117), dayWeight) * (0.014 + 0.986 * pow2(vLmCoord.y));
        #endif
        vec3 refracted = bgColor * transmittance + waterScatter * (1.0 - transmittance);

        // Reflection: Physical Sky + High-Range Water SSR
        vec3 R = reflect(-V, N);
        // Below the geometric horizon the reflected ray would hit the
        // submerged bed. Limit only its downward component at grazing angles.
        if (abs(vGeoNormalWorld.y)>0.85 && R.y<0.015) {
            R.y = 0.015*0.015 / max(0.030 - R.y,0.015);
            R = safeNormalize(R);
        }
        #if defined(DIMENSION_NETHER)
            vec3 skyRefl = vec3(0.24, 0.07, 0.04);
        #elif defined(DIMENSION_END)
            vec3 skyRefl = vec3(0.06, 0.04, 0.14);
        #else
            vec3 skyRefl = evaluateOverworldSky(vec3(R.x, max(R.y, 0.02), R.z), sunDir, moonDir, rainStrength, frameTimeCounter, false);
            // Reflect the same animated sky using the actual wave normal.
            // This enters the sky side of SSR only. Shore hits replace it.
            if (sunDir.y < .08 && R.y > 0. && vLmCoord.y > .01) {
                float visibility = nightVisibility(1.-smoothstep(-.10,.08,sunDir.y),rainStrength,dot(R,moonDir));
                if (visibility > .01) {
                    float access = smoothstep(.08,.84,vLmCoord.y);
                    #if defined(DIMENSION_OVERWORLD) && VOLUMETRIC_CLOUDS > 0
                        access *= reflectedCloudAccess(R);
                    #endif
                    skyRefl += access * evaluateStars(R,visibility,frameTimeCounter);
                }
            }
            // Water reflects the upper hemisphere. Avoid a uniformly peach mirror at grazing angles.
            float twilight = 1.0 - smoothstep(0.04,0.45,abs(sunDir.y));
            skyRefl *= vLmCoord.y * (0.18 + 0.82 * vLmCoord.y)
                     * mix(vec3(0.86,0.90,0.94),vec3(0.235,0.305,0.405),twilight);
        #endif

        vec3 reflection = skyRefl;
        #if WATER_SSR == 1
            vec3 viewReflDir = safeNormalize(mat3(gbufferModelView) * R);
            vec3 faceGeoN = (dot(vGeoNormalWorld, V) < 0.0) ? -vGeoNormalWorld : vGeoNormalWorld;
            vec3 viewGeoN = safeNormalize(mat3(gbufferModelView) * faceGeoN);
            vec4 ssr = traceScreenSpaceReflection(colortex7, depthtex1, vViewPos, viewReflDir, viewGeoN, gbufferProjection, gbufferProjectionInverse, gl_FragCoord.xy, frameCounter, 0.03, true);
            // The reflected scene already contains the lighting at the hit.
            // Temper bright low-angle reflections to retain the dark bank.
            #if defined(DIMENSION_NETHER) || defined(DIMENSION_END)
                reflection = mix(skyRefl, ssr.rgb, ssr.a);
            #else
                vec3 reflectedScene = ssr.rgb * mix(1.0,0.72,twilight);
                reflection = mix(skyRefl, reflectedScene, ssr.a);
            #endif
        #endif

        // Crisp sparkling sun/moon specular glints on wave crests
        #if !defined(DIMENSION_NETHER) && !defined(DIMENSION_END)
            vec3 lightDir = (sunDir.y >= 0.0) ? sunDir : moonDir;
            vec3 lightCol = (sunDir.y >= 0.0) ? getSunIrradiance(sunDir, rainStrength) : getMoonIrradiance(moonDir, rainStrength);
            lightCol *= smoothstep(0.0, 0.025, abs(sunDir.y));
            vec3 H = safeNormalize(V + lightDir);
            float ndoth = saturate(dot(N, H));
            float specTight = distributionGGX(ndoth, 0.022) * 0.22;
            float specBroad = distributionGGX(ndoth, 0.120) * 0.04;
            #if SOLIS_RADIANCE > 0
                float visible = solisGlintVisibility(vFeetPos,lightDir);
                #if WATER_SSR == 1
                    // A reflected bank intercepts the path towards the sun.
                    visible *= 1.0 - smoothstep(0.12,0.94,ssr.a);
                #endif
                // Resolve a finite solar disc along the reflected ray. A sharp
                // angular core breaks into glints on capillary waves. A broader,
                // low-energy skirt accounts for unresolved distant slopes.
                vec3 delta = R - lightDir;
                float angular2 = dot(delta,delta);
                float distanceFade = smoothstep(18.0,105.0,length(vFeetPos));
                float radius2 = mix(0.00061,0.00124,distanceFade);
                float disc = 1.0 - smoothstep(0.18*radius2,1.56*radius2,angular2);
                float skirt = pow2(0.0036 / (0.0036 + angular2));
                float glint = (disc * mix(8.7,4.8,distanceFade) + 0.34*skirt) * visible;
                reflection += lightCol * glint * pow2(vLmCoord.y);
            #else
                reflection += lightCol * (specTight + specBroad) * pow2(vLmCoord.y);
            #endif
        #endif

        float NdotV = max(dot(N, V), 0.02);
        float fresnel = fresnelSchlick(NdotV, vec3(0.0204)).r;
        float shoreFade = smoothstep(0.0, 0.34, rawWaterDepth);
        vec3 finalWater = mix(refracted, reflection, saturate(fresnel) * shoreFade);

        outColor = vec4(max(finalWater, vec3(0.0)), 1.0);
        return;
    }

    // =========================================================================
    // Case 2: Clear Glass, Stained Glass, Tinted Glass, Ice (Full SSR + Fresnel + Specular!)
    // =========================================================================
    vec4 texCol = texture(gtexture, vTexCoord) * vColor;
    #if OVERLAY_GUARD == 1
        // Unmapped translucent geometry without normals/lightmap may be mod overlays.
        if (vMatId == MAT_DEFAULT && texCol.a < 0.999 && vColor.a < 0.999 && max(vLmCoord.x,vLmCoord.y) < 0.001) {
            if (texCol.a < 0.001) discard;
            outColor = vec4(srgbToLinear(texCol.rgb), texCol.a);
            return;
        }
    #endif
    bool isGlassOrIce = (vMatId == MAT_GLASS || vMatId == MAT_ICE);

    // Do NOT discard transparent center of clear glass panes so the whole sheet reflects!
    if (!isGlassOrIce && texCol.a < (OVERLAY_GUARD == 1 ? 0.001 : 0.01)) discard;

    vec3 N = safeNormalize(vGeoNormalWorld);
    if (dot(N, V) < 0.0) N = -N;
    vec3 R = reflect(-V, N);
    float NdotV = max(dot(N, V), 0.02);

    if (isGlassOrIce) {
        bool isClearPane = (vMatId == MAT_GLASS && texCol.a < 0.08);
        vec3 glassAlbedo = isClearPane ? vec3(0.92, 0.97, 1.00) : srgbToLinear(texCol.rgb);
        float tintAlpha  = isClearPane ? 0.06 : saturate(texCol.a);

        // Direct lighting on opaque glass frame / ice crystals (includeCelestial=false prevents unshadowed sun-disc glare)
        #if defined(DIMENSION_NETHER)
            vec3 skyRefl = vec3(0.28, 0.09, 0.05);
            vec3 directLit = vec3(0.45, 0.18, 0.10);
        #elif defined(DIMENSION_END)
            vec3 skyRefl = vec3(0.09, 0.06, 0.20);
            vec3 directLit = vec3(0.32, 0.26, 0.48);
        #else
            vec3 skyRefl = evaluateOverworldSky(R, sunDir, moonDir, rainStrength, frameTimeCounter, false);
            skyRefl *= pow2(vLmCoord.y);
            vec3 lightDir = (sunDir.y >= 0.0) ? sunDir : moonDir;
            vec3 lightCol = (sunDir.y >= 0.0) ? getSunIrradiance(sunDir, rainStrength) : getMoonIrradiance(moonDir, rainStrength);
            lightCol *= smoothstep(0.0, 0.025, abs(sunDir.y));
            #if SOLIS_RADIANCE > 0
                lightCol *= solisGlintVisibility(vFeetPos,lightDir);
            #endif
            vec3 directLit = lightCol * saturate(dot(N, lightDir)) * INV_PI + getSkyAmbient(N, sunDir, rainStrength);
            directLit *= smoothstep(0.0,0.58,vLmCoord.y);
        #endif

        vec3 blockLit = vec3(1.0, 0.59, 0.29) * pow4(vLmCoord.x) * 1.62;
        vec3 surfaceTint = glassAlbedo * (directLit * (0.25 + 0.75 * vLmCoord.y) + blockLit);

        // High-Range Real-Time SSR Reflection on glass & ice (energy-conserving, no 1.08x boost!)
        vec3 reflection = skyRefl;
        #if WATER_SSR == 1 || SSR_ENABLED == 1
            vec3 viewReflDir = safeNormalize(mat3(gbufferModelView) * R);
            vec3 viewGeoN = safeNormalize(mat3(gbufferModelView) * N);
            vec4 ssr = traceScreenSpaceReflection(colortex7, depthtex1, vViewPos, viewReflDir, viewGeoN, gbufferProjection, gbufferProjectionInverse, gl_FragCoord.xy, frameCounter, (vMatId == MAT_ICE) ? 0.10 : 0.02);
            reflection = mix(skyRefl, ssr.rgb, ssr.a);
        #endif

        // Crisp architectural sun/moon specular highlight on glass & ice
        #if !defined(DIMENSION_NETHER) && !defined(DIMENSION_END)
            vec3 H = safeNormalize(V + lightDir);
            float spec = distributionGGX(saturate(dot(N, H)), (vMatId == MAT_ICE) ? 0.08 : 0.025) * 0.24;
            #if SOLIS_RADIANCE > 0
                spec /= 1.0 + spec * 0.04;
            #endif
            reflection += lightCol * spec * pow2(vLmCoord.y);
        #endif

        if (vMatId == MAT_ICE) {
            // Frosted ice keeps subtle refractive shift against opaque colortex7
            vec3 Nview = safeNormalize(mat3(gbufferModelView) * N);
            vec2 refractUV = clamp(screenUV + Nview.xy * 0.012, vec2(0.002), vec2(0.998));
            if (texture(depthtex1, refractUV).r <= gl_FragCoord.z) refractUV = screenUV;
            vec3 bgColor = texture(colortex7, refractUV).rgb;
            vec3 transmitted = bgColor * mix(vec3(1.0), glassAlbedo * 1.12, saturate(tintAlpha * 0.80));
            vec3 baseIce = mix(transmitted, surfaceTint, saturate(tintAlpha * 0.55));
            float iceFresnel = clamp(fresnelSchlick(NdotV, vec3(0.05)).r * 1.05 + 0.04, 0.04, 0.88);
            outColor = vec4(max(mix(baseIce, reflection, iceFresnel), vec3(0.0)), 1.0);
            return;
        }

        // Architectural flat glass: exact hardware translucent alpha blending (zero lateral distortion, preserves back faces & water!)
        float reflFactor = clamp(fresnelSchlick(NdotV, vec3(0.045)).r * 0.92 + 0.05, 0.05, 0.88);
        float surfAlpha  = isClearPane ? 0.0 : saturate(texCol.a);
        float outAlpha   = saturate(mix(surfAlpha, 1.0, reflFactor));
        vec3 premulCol   = surfaceTint * (surfAlpha * (1.0 - reflFactor)) + reflection * reflFactor;
        outColor = vec4(max(premulCol / max(outAlpha, 1e-4), vec3(0.0)), outAlpha);
        return;
    }

    // Other translucents (portals, slime, honey, tinted particles)
    vec3 albedo = srgbToLinear(texCol.rgb);
    #if defined(DIMENSION_NETHER)
        vec3 skyRefl = vec3(0.24, 0.07, 0.04);
        vec3 direct = vec3(0.45, 0.18, 0.10);
    #elif defined(DIMENSION_END)
        vec3 skyRefl = vec3(0.07, 0.05, 0.15);
        vec3 direct = vec3(0.32, 0.26, 0.48);
    #else
        vec3 skyRefl = evaluateOverworldSky(R, sunDir, moonDir, rainStrength, frameTimeCounter, false);
        vec3 lightDir = (sunDir.y >= 0.0) ? sunDir : moonDir;
        vec3 direct = ((sunDir.y >= 0.0) ? getSunIrradiance(sunDir, rainStrength) : getMoonIrradiance(moonDir, rainStrength)) * smoothstep(0.0, 0.025, abs(sunDir.y)) * saturate(dot(N, lightDir)) * INV_PI;
        direct += getSkyAmbient(N, sunDir, rainStrength);
        direct *= smoothstep(0.0,0.58,vLmCoord.y);
    #endif

    vec3 blockLit = vec3(1.0, 0.59, 0.29) * pow4(vLmCoord.x) * 1.62;
    vec3 surface = albedo * (direct * (0.22 + 0.78 * vLmCoord.y) + blockLit);

    if (vMatId == MAT_PORTAL) {
        surface = albedo * 3.5;
    }

    float fresnel = fresnelSchlick(NdotV, vec3(0.04)).r;
    vec3 result = mix(surface, skyRefl, fresnel * 0.14);

    outColor = vec4(max(result, vec3(0.0)), texCol.a);
}
