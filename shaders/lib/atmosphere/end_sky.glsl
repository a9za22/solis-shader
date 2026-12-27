#ifndef SOLIS_END_SKY_GLSL
#define SOLIS_END_SKY_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

// Heroic End Black Hole sky direction (world space)
const vec3 END_BH_DIR = vec3(0.3919, 0.5487, -0.7386);

vec3 getEndKeyLightDir() {
    return safeNormalize(END_BH_DIR);
}

// Sculpted high-contrast End Island lighting (silver-violet key from black hole + crisp void rim)
vec3 getEndAmbientLighting(vec3 normalWorld) {
    vec3 keyDir = getEndKeyLightDir();
    float ndotl = saturate(dot(normalWorld, keyDir));
    float up = saturate(normalWorld.y * 0.5 + 0.5);

    vec3 keyCol  = vec3(0.82, 0.66, 1.18) * 0.85;
    vec3 nebAmb  = mix(vec3(0.055, 0.038, 0.115), vec3(0.165, 0.125, 0.300), up);
    vec3 rimGlow = vec3(0.52, 0.28, 0.96) * pow(1.0 - abs(normalWorld.y), 2.2) * 0.24;

    return nebAmb + keyCol * (0.24 + 0.76 * ndotl) + rimGlow;
}

// Seamless 3D triplanar sampling on the unit sphere (zero atan meridian seam, zero polar pinch!)
vec3 sampleEndTriplanar(sampler2D tex, vec3 dir, float scale, vec2 drift) {
    vec3 w = pow(abs(dir), vec3(4.0));
    w /= max(w.x + w.y + w.z, 1e-5);
    vec3 sx = textureLod(tex, dir.yz * scale + drift, 0.0).rgb;
    vec3 sy = textureLod(tex, dir.zx * scale + drift * 1.13 + vec2(0.37, 0.19), 0.0).rgb;
    vec3 sz = textureLod(tex, dir.xy * scale + drift * 0.87 + vec2(0.71, 0.53), 0.0).rgb;
    return sx * w.x + sy * w.y + sz * w.z;
}

// Velvety Deep-Space Nebula & Multi-Tint Starfield using pre-baked smooth Perlin FBM (colortex11)
vec3 evaluateEndNebula(sampler2D smoothNoiseTex, vec3 dir, float time) {
    vec3 d = safeNormalize(dir);
    float bright = float(END_NEBULA_BRIGHTNESS);

    // Tilted galactic band plane sweeping gracefully across the sky
    vec3 galAxis = safeNormalize(vec3(0.28, 0.78, 0.55));
    float galPlane = exp(-pow2(dot(d, galAxis) * 3.2));

    // Seamless domain-warped 3D triplanar nebula clouds (zero static snow, zero meridian seam, zero pole pinch!)
    vec3 rotD = d;
    rotD.xz = rot2D(time * 0.0025) * rotD.xz;
    vec3 s1 = sampleEndTriplanar(smoothNoiseTex, rotD, 0.52, vec2(0.0));
    float n1 = s1.r;
    vec3 warpD = safeNormalize(rotD + (s1 - 0.5) * 0.34);
    vec3 s2 = sampleEndTriplanar(smoothNoiseTex, warpD, 1.08, vec2(0.27, -0.19));
    float n2 = s2.g;
    float wisp = s2.b;

    vec3 deepVoid   = vec3(0.004, 0.003, 0.011);
    vec3 indigoNeb  = vec3(0.055, 0.028, 0.165) * smoothstep(0.34, 0.76, n1);
    vec3 violetNeb  = vec3(0.240, 0.075, 0.380) * smoothstep(0.42, 0.80, n2) * (0.35 + 1.15 * galPlane);
    vec3 cyanFilam  = vec3(0.065, 0.320, 0.520) * smoothstep(0.48, 0.82, wisp) * (0.35 + 0.95 * galPlane);
    vec3 goldCore   = vec3(0.420, 0.240, 0.140) * pow(saturate(galPlane * n1 * n2 * 2.2), 2.5) * 0.55;

    vec3 nebula = deepVoid + (indigoNeb + violetNeb + cyanFilam + goldCore) * (0.88 * bright);

    // Crisp twinkling multi-color starfield
    vec3 grid = d * 215.0;
    vec3 cell = floor(grid);
    vec3 local = fract(grid) - 0.5;
    vec3 rnd = hash33(cell);
    if (rnd.x > 0.946) {
        float dist = length(local - (rnd - 0.5) * 0.6);
        float twinkle = 0.80 + 0.20 * sin(time * (2.0 + rnd.y * 4.5) + rnd.z * TAU);
        float s = (1.0 - smoothstep(0.02, 0.15, dist)) * twinkle * pow(saturate((rnd.x - 0.946) / 0.054), 1.35);
        vec3 sCol = mix(vec3(0.68, 0.84, 1.0), vec3(1.0, 0.80, 0.94), rnd.y);
        nebula += sCol * (s * 2.2 * bright);
    }

    return nebula;
}

// Adaptive 30-Step Interstellar-Style Gravitational-Lensing Black Hole + Swirling Accretion Disk
vec3 evaluateEndSky(sampler2D smoothNoiseTex, vec3 rayDir, float time) {
    vec3 rd = safeNormalize(rayDir);

    #if END_BLACKHOLE == 0
        return evaluateEndNebula(smoothNoiseTex, rd, time);
    #else
        vec3 bhCenter = safeNormalize(END_BH_DIR);
        float cosToBH = dot(rd, bhCenter);

        float outerCorona = pow(saturate(cosToBH), 28.0) * 0.18;
        if (cosToBH < 0.78) {
            return evaluateEndNebula(smoothNoiseTex, rd, time) + vec3(0.45, 0.24, 0.82) * outerCorona;
        }

        // Majestic horizontal Gargantua orientation tilted ~18 deg toward viewer!
        vec3 bhRight = safeNormalize(cross(bhCenter, vec3(0.0, 1.0, 0.0)));
        vec3 bhUp    = safeNormalize(cross(bhRight, bhCenter));
        vec3 diskNormal = safeNormalize(bhUp * 0.94 - bhCenter * 0.30 + bhRight * 0.16);
        vec3 diskU = safeNormalize(cross(diskNormal, bhCenter));
        vec3 diskV = safeNormalize(cross(diskNormal, diskU));

        vec3 pos = -bhCenter * 10.0;
        vec3 vel = rd;

        const float EVENT_HORIZON = 0.78;
        const float DISK_INNER    = 1.15;
        const float DISK_OUTER    = 3.85;
        const float GRAV_STRENGTH = 0.88;

        vec3 diskAccum = vec3(0.0);
        float diskAlpha = 0.0;
        float minR = 100.0;
        bool swallowed = false;

        for (int i = 0; i < 30; i++) {
            float rSq = dot(pos, pos);
            float r = sqrt(rSq);
            minR = min(minR, r);
            if (r < EVENT_HORIZON) {
                swallowed = true;
                break;
            }
            if (r > 15.0 && i > 6) break;

            float dt = clamp(r * 0.175, 0.070, 0.82);
            vec3 accel = -pos * (GRAV_STRENGTH / max(rSq * r, 0.08));
            vec3 nextVel = safeNormalize(vel + accel * dt);
            vec3 nextPos = pos + nextVel * dt;

            float h0 = dot(pos, diskNormal);
            float h1 = dot(nextPos, diskNormal);

            if (h0 * h1 <= 0.0) {
                float frac = abs(h0) / max(abs(h0) + abs(h1), 1e-5);
                vec3 hit = mix(pos, nextPos, frac);
                float hitR = length(hit);

                if (hitR >= DISK_INNER && hitR <= DISK_OUTER) {
                    float uCoord = dot(hit, diskU);
                    float vCoord = dot(hit, diskV);
                    float angle  = atan(vCoord, uCoord);
                    float radial = saturate((hitR - DISK_INNER) / (DISK_OUTER - DISK_INNER));

                    // Smooth spiraling plasma filaments sampled from pre-baked Perlin FBM!
                    float swirl = angle * (0.5 * INV_PI) + time * (0.06 / (0.35 + radial)) + 0.85 / (0.42 + radial);
                    float b1 = textureLod(smoothNoiseTex, vec2(radial * 1.4, swirl * 1.0), 0.0).r;
                    float b2 = textureLod(smoothNoiseTex, vec2(radial * 3.2, swirl * 2.0), 0.0).g;
                    float bands = smoothstep(0.22, 0.82, b1 * 0.62 + b2 * 0.38);

                    // Relativistic Doppler beaming (approaching side hotter white-gold, receding side violet-crimson)
                    float approach = dot(safeNormalize(cross(diskNormal, hit)), -rd);
                    float doppler = 0.62 + 0.78 * saturate(approach * 0.5 + 0.5);

                    float edgeProfile = smoothstep(0.0, 0.08, radial) * (1.0 - smoothstep(0.15, 1.0, radial));
                    float intensity = edgeProfile * (0.35 + 1.15 * bands) * doppler * 4.2;

                    vec3 innerCol = mix(vec3(1.35, 0.95, 1.35), vec3(1.45, 1.25, 0.95), saturate(approach * 0.5 + 0.5));
                    vec3 midCol   = mix(vec3(1.15, 0.42, 0.88), vec3(1.42, 0.68, 0.30), 0.52);
                    vec3 outerCol = vec3(0.32, 0.09, 0.64);
                    vec3 ringCol  = mix(innerCol, midCol, smoothstep(0.0, 0.42, radial));
                    ringCol = mix(ringCol, outerCol, smoothstep(0.38, 1.0, radial));

                    float stepA = saturate(edgeProfile * (0.40 + 0.72 * bands));
                    diskAccum += (1.0 - diskAlpha) * ringCol * intensity;
                    diskAlpha = saturate(diskAlpha + stepA * (1.0 - diskAlpha));
                }
            }

            pos = nextPos;
            vel = nextVel;
        }

        // Seamless gravitational-lensing boundary fade eliminates any outer cone seam!
        float bendFade = smoothstep(0.78, 0.91, cosToBH);
        vec3 bentBgDir = safeNormalize(mix(rd, vel, bendFade));
        vec3 bg = swallowed ? vec3(0.0) : evaluateEndNebula(smoothNoiseTex, bentBgDir, time);
        float photonRing = swallowed ? 0.0 : exp(-max(minR - EVENT_HORIZON * 1.16, 0.0) * 14.0) * 2.8 * bendFade;
        vec3 photonCol = vec3(1.25, 0.96, 1.45) * photonRing;

        float coronaMask = swallowed ? 0.0 : (outerCorona * (1.0 - diskAlpha));
        return bg * (1.0 - diskAlpha) + diskAccum + photonCol * (1.0 - diskAlpha * 0.65) + vec3(0.45, 0.24, 0.82) * coronaMask;
    #endif
}

// Crystal-clear foreground (0..24m) + dreamy deep-indigo End Void Distance Fog
vec3 applyEndFog(vec3 sceneColor, vec3 feetPos, vec3 rayDir, float farPlane, float time) {
    float dist = length(feetPos);
    float fogScale = float(FOG_DENSITY);
    float effDist = max(dist - 24.0, 0.0);
    float expFog = 1.0 - exp(-effDist * 0.0026 * fogScale);
    float borderFog = smoothstep(farPlane * 0.68, farPlane * 0.98, dist);
    float fogFactor = saturate(max(expFog * 0.68, borderFog));
    if (fogFactor <= 0.001) return sceneColor;

    vec3 fogCol = vec3(0.048, 0.032, 0.095) * float(END_NEBULA_BRIGHTNESS);
    return mix(sceneColor, fogCol, fogFactor);
}

#endif
