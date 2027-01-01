#ifndef SOLIS_WATER_GLSL
#define SOLIS_WATER_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

// Neighbouring finite differences often share the same noise lattice.
// Reuse only its four corner hashes. Keep independent quintic interpolation
// at each height and handle crossings of a lattice edge explicitly.
vec3 solisWaveSamples(vec2 p, vec2 px, vec2 pz) {
    vec2 cell = floor(p);
    vec2 f = quintic(fract(p));
    float a = hash12(cell);
    float b = hash12(cell+vec2(1.,0.));
    float c = hash12(cell+vec2(0.,1.));
    float d = hash12(cell+vec2(1.));
    float h = mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
    if (any(notEqual(floor(px),cell)) || any(notEqual(floor(pz),cell)))
        return vec3(h,valueNoise2D(px),valueNoise2D(pz));
    vec2 x = quintic(fract(px));
    vec2 z = quintic(fract(pz));
    float hx = mix(mix(a,b,x.x),mix(c,d,x.x),x.y);
    float hz = mix(mix(a,b,z.x),mix(c,d,z.x),z.y);
    return vec3(h,hx,hz);
}

vec3 computeWaterNormal(vec3 worldPos, vec3 geoNormalWorld, float time, float rain, float camDist) {
    float highFade = exp(-camDist * 0.024);
    float eps = 0.055 + camDist * 0.0025;
    float waveAmp = float(WATER_WAVE_STRENGTH) * (0.085 + rain * 0.035) * mix(0.45, 1.0, exp(-camDist * 0.012));

    vec2 w0 = worldPos.xz;
    vec2 wx = w0 + vec2(eps,0.);
    vec2 wz = w0 + vec2(0.,eps);
    vec2 p10 = w0 * 0.44 + vec2(time * 0.50, time * 0.26);
    vec2 p1x = wx * 0.44 + vec2(time * 0.50, time * 0.26);
    vec2 p1z = wz * 0.44 + vec2(time * 0.50, time * 0.26);
    vec3 n1 = solisWaveSamples(p10,p1x,p1z);
    vec3 heights = sin(vec3(p10.x,p1x.x,p1z.x)*2.0+n1*2.0)*0.42;
    vec2 p20 = vec2(w0.x * 0.68 - w0.y * 0.54, w0.x * 0.54 + w0.y * 0.68) + vec2(-time * 0.58, time * 0.40);
    vec2 p2x = vec2(wx.x * 0.68 - wx.y * 0.54, wx.x * 0.54 + wx.y * 0.68) + vec2(-time * 0.58, time * 0.40);
    vec2 p2z = vec2(wz.x * 0.68 - wz.y * 0.54, wz.x * 0.54 + wz.y * 0.68) + vec2(-time * 0.58, time * 0.40);
    vec3 n2 = vec3(valueNoise2D(p20),valueNoise2D(p2x),valueNoise2D(p2z));
    heights += n2*0.36;
    if (highFade > 0.02) {
        vec2 p30 = vec2(w0.x * 0.28 - w0.y * 1.72, w0.x * 1.72 + w0.y * 0.28) + vec2(time * 0.80, -time * 0.56);
        vec2 p3x = vec2(wx.x * 0.28 - wx.y * 1.72, wx.x * 1.72 + wx.y * 0.28) + vec2(time * 0.80, -time * 0.56);
        vec2 p3z = vec2(wz.x * 0.28 - wz.y * 1.72, wz.x * 1.72 + wz.y * 0.28) + vec2(time * 0.80, -time * 0.56);
        vec3 n3 = vec3(valueNoise2D(p30),valueNoise2D(p3x),valueNoise2D(p3z));
        vec2 p40 = vec2(-w0.x * 2.35 - w0.y * 2.35, w0.x * 2.35 - w0.y * 2.35) + vec2(-time * 1.05, -time * 0.78);
        vec2 p4x = vec2(-wx.x * 2.35 - wx.y * 2.35, wx.x * 2.35 - wx.y * 2.35) + vec2(-time * 1.05, -time * 0.78);
        vec2 p4z = vec2(-wz.x * 2.35 - wz.y * 2.35, wz.x * 2.35 - wz.y * 2.35) + vec2(-time * 1.05, -time * 0.78);
        vec3 n4 = vec3(valueNoise2D(p40),valueNoise2D(p4x),valueNoise2D(p4z));
        heights += (n3*0.20+n4*0.10)*highFade;
    }
    float h0=heights.x, hx=heights.y, hz=heights.z;

    vec2 grad = vec2(h0 - hx, h0 - hz) * (waveAmp / eps);
    #if SOLIS_RADIANCE > 0
        // Two short gravity-capillary trains ride on the four original bands.
        // Their world-space slopes modulate reflection without moving shore vertices.
        vec2 p = worldPos.xz;
        vec2 phase = vec2(dot(p,vec2(7.9,4.8)),dot(p,vec2(-5.6,12.3)));
        phase += vec2(3.7,-4.75)*time + vec2(4.2,-3.3)*h0;
        vec2 slope = cos(phase) * vec2(0.013,0.010);
        grad += (vec2(0.85,0.52)*slope.x + vec2(-0.41,0.91)*slope.y)
              * (float(WATER_WAVE_STRENGTH) * exp(-camDist*0.021));
    #endif
    vec3 waveN = safeNormalize(vec3(grad.x, 1.0, grad.y));
    return safeNormalize(mix(geoNormalWorld, waveN, smoothstep(0.15, 0.88, abs(geoNormalWorld.y))));
}

// Caustic web from two bilinear Voronoi lookups.
float computeWaterCausticsFast(sampler2D weatherCausticTex, vec3 bedWorldPos, vec3 sunDir, float time) {
    #if WATER_CAUSTICS == 0
        return 0.0;
    #else
        if (sunDir.y <= 0.04) return 0.0;
        vec2 projXZ = bedWorldPos.xz - (sunDir.xz / max(sunDir.y, 0.28)) * (bedWorldPos.y * 0.35);
        vec2 uv1 = projXZ * 0.068 + vec2(time * 0.024, time * 0.015);
        vec2 uv2 = vec2(projXZ.x * 0.076 - projXZ.y * 0.069, projXZ.x * 0.069 + projXZ.y * 0.076) - vec2(time * 0.019, -time * 0.022);

        float c1 = textureLod(weatherCausticTex, uv1, 0.0).a;
        float c2 = textureLod(weatherCausticTex, uv2, 0.0).a;
        float caustic = pow(saturate(c1 * 0.60 + c2 * 0.55 + c1 * c2 * 1.45), 1.30);
        return caustic * smoothstep(0.04, 0.32, sunDir.y);
    #endif
}

// Vivid Beer-Lambert wavelength absorption (crystal turquoise shallows -> deep sapphire)
vec3 computeWaterTransmittance(float waterDepth) {
    float clarity = float(WATER_CLARITY);
    vec3 sigma = vec3(0.44, 0.165, 0.095) / max(clarity, 0.35);
    return exp(-sigma * max(waterDepth, 0.0));
}

#endif
