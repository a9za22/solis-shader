#ifndef SOLIS_END_SKY_GLSL
#define SOLIS_END_SKY_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

// Iconic End Black Hole sky position (world-space direction)
const vec3 END_BH_DIR = vec3(0.3919, 0.5487, -0.7386); // normalized(0.42, 0.59, -0.79)

// End Island key light direction (originating from the accretion disk / black hole)
vec3 getEndKeyLightDir() {
    return safeNormalize(END_BH_DIR);
}

// End Island ambient & directional lighting (keeps End Stone & Obsidian crisp and playable)
vec3 getEndAmbientLighting(vec3 normalWorld) {
    vec3 keyDir = getEndKeyLightDir();
    float ndotl = saturate(dot(normalWorld, keyDir));
    float up = saturate(normalWorld.y * 0.5 + 0.5);

    vec3 keyCol   = vec3(0.72, 0.58, 1.05) * 0.72;
    vec3 nebAmb   = mix(vec3(0.06, 0.04, 0.11), vec3(0.16, 0.12, 0.28), up);
    vec3 rimGlow  = vec3(0.45, 0.25, 0.85) * pow(1.0 - abs(normalWorld.y), 2.0) * 0.18;

    return nebAmb + keyCol * (0.28 + 0.72 * ndotl) + rimGlow;
}

// Deep Cosmic Nebula & Multi-Tint Starfield
vec3 evaluateEndNebula(vec3 dir, float time) {
    vec3 d = safeNormalize(dir);
    float bright = float(END_NEBULA_BRIGHTNESS);

    // Tilted galactic plane
    vec3 galAxis = safeNormalize(vec3(0.32, 0.76, 0.56));
    float galPlane = exp(-pow2(dot(d, galAxis) * 3.2));

    vec3 rotD = d;
    rotD.xz = rot2D(time * 0.004) * rotD.xz;

    float n1 = fbm3D(rotD * 3.4 + vec3(1.5, 2.1, -0.8), 4);
    float n2 = fbm3D(rotD * 7.2 - vec3(n1 * 1.4), 4);

    vec3 deepVoid   = vec3(0.008, 0.006, 0.018);
    vec3 indigoNeb  = vec3(0.09,  0.05,  0.24) * smoothstep(0.32, 0.78, n1);
    vec3 violetNeb  = vec3(0.30,  0.10,  0.46) * smoothstep(0.42, 0.82, n2) * (0.45 + 0.95 * galPlane);
    vec3 cyanFilam  = vec3(0.08,  0.34,  0.52) * pow(saturate(n1 * n2 * 1.9), 2.6) * (0.55 + 0.85 * galPlane);

    vec3 nebula = deepVoid + (indigoNeb + violetNeb + cyanFilam) * (0.85 * bright);

    // Crisp multi-color cosmic starfield
    vec3 grid = d * 210.0;
    vec3 cell = floor(grid);
    vec3 local = fract(grid) - 0.5;
    vec3 rnd = hash33(cell);
    if (rnd.x > 0.952) {
        float dist = length(local - (rnd - 0.5) * 0.6);
        float twinkle = 0.80 + 0.20 * sin(time * (2.0 + rnd.y * 4.5) + rnd.z * TAU);
        float s = smoothstep(0.16, 0.02, dist) * twinkle * pow(saturate((rnd.x - 0.952) / 0.048), 1.3);
        vec3 sCol = mix(vec3(0.68, 0.80, 1.0), vec3(1.0, 0.76, 0.95), rnd.y);
        nebula += sCol * (s * 1.75 * bright);
    }

    return nebula;
}

// Raymarched Schwarzschild Gravitational-Lensing Black Hole + Relativistic Accretion Disk
vec3 evaluateEndSky(vec3 rayDir, float time) {
    vec3 rd = safeNormalize(rayDir);

    #if END_BLACKHOLE == 0
        return evaluateEndNebula(rd, time);
    #else
        vec3 bhCenter = safeNormalize(END_BH_DIR);
        float cosToBH = dot(rd, bhCenter);

        // Outside gravitational influence cone -> pure cosmic nebula
        if (cosToBH < 0.72) {
            return evaluateEndNebula(rd, time);
        }

        // Build local orthonormal coordinate system around black hole sky center
        vec3 bhUp    = safeNormalize(cross(vec3(0.0, 1.0, 0.0), bhCenter));
        vec3 bhRight = safeNormalize(cross(bhCenter, bhUp));
        // Tilt the accretion disk gracefully ~22 deg toward viewer
        vec3 diskNormal = safeNormalize(bhUp * 0.91 + bhCenter * 0.36 + bhRight * 0.18);
        vec3 diskU = safeNormalize(cross(diskNormal, bhCenter));
        vec3 diskV = safeNormalize(cross(diskNormal, diskU));

        // Raymarch in normalized black hole coordinates (BH at origin, camera at -bhCenter * 10.0)
        vec3 pos = -bhCenter * 10.0;
        vec3 vel = rd;

        const float EVENT_HORIZON = 0.68;
        const float DISK_INNER    = 1.02;
        const float DISK_OUTER    = 3.45;
        const float GRAV_STRENGTH = 0.78;

        vec3 diskAccum = vec3(0.0);
        float diskAlpha = 0.0;
        bool swallowed = false;

        for (int i = 0; i < 40; i++) {
            float r = length(pos);
            if (r < EVENT_HORIZON) {
                swallowed = true;
                break;
            }
            if (r > 16.0 && i > 8) break;

            // Gravitational deflection toward origin (approximating null geodesic)
            float dt = clamp(r * 0.14, 0.055, 0.55);
            vec3 accel = -pos * (GRAV_STRENGTH / max(r * r * r, 0.08));
            vec3 nextVel = safeNormalize(vel + accel * dt);
            vec3 nextPos = pos + nextVel * dt;

            // Check equatorial accretion disk plane crossing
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

                    // Keplerian differential swirl speed (inner orbits faster)
                    float swirlAngle = angle + time * (0.55 / (0.35 + radial)) + 4.8 / (0.45 + radial);
                    vec2 ringUV = vec2(cos(swirlAngle), sin(swirlAngle)) * (1.2 + radial * 2.5);
                    float bands = fbm2D(vec2(radial * 9.0, swirlAngle * 1.4), 3);
                    float filaments = 0.55 + 0.65 * valueNoise2D(ringUV * 2.2);

                    // Relativistic Doppler beaming (approaching left side brighter & hotter)
                    float doppler = 0.72 + 0.58 * saturate(dot(safeNormalize(cross(diskNormal, hit)), -rd) * 0.5 + 0.5);

                    float edgeProfile = smoothstep(0.0, 0.09, radial) * smoothstep(1.0, 0.18, radial);
                    float intensity = edgeProfile * bands * filaments * doppler * 3.8;

                    // Hot white-gold photon ring -> luminous amber-violet -> deep magenta outer dust
                    vec3 innerCol = vec3(1.15, 0.95, 1.35);
                    vec3 midCol   = vec3(0.95, 0.42, 1.15);
                    vec3 outerCol = vec3(0.32, 0.12, 0.65);
                    vec3 ringCol  = mix(innerCol, midCol, smoothstep(0.0, 0.42, radial));
                    ringCol = mix(ringCol, outerCol, smoothstep(0.38, 1.0, radial));

                    float stepA = saturate(edgeProfile * bands * 0.85);
                    diskAccum += (1.0 - diskAlpha) * ringCol * intensity;
                    diskAlpha = saturate(diskAlpha + stepA * (1.0 - diskAlpha));
                }
            }

            // Photon sphere subtle glowing halo right around the event horizon
            float photonGlow = exp(-abs(r - EVENT_HORIZON * 1.32) * 5.2) * dt * 0.28;
            diskAccum += (1.0 - diskAlpha) * vec3(0.92, 0.68, 1.35) * photonGlow;

            pos = nextPos;
            vel = nextVel;
        }

        // Background nebula sampled along gravitationally bent outgoing ray `vel`
        vec3 bg = swallowed ? vec3(0.0) : evaluateEndNebula(vel, time);
        return bg * (1.0 - diskAlpha) + diskAccum;
    #endif
}

// Soft deep-violet End Void Distance Fog
vec3 applyEndFog(vec3 sceneColor, vec3 feetPos, vec3 rayDir, float farPlane, float time) {
    float dist = length(feetPos);
    float fogScale = float(FOG_DENSITY);
    float expFog = 1.0 - exp(-dist * 0.0032 * fogScale);
    float borderFog = smoothstep(farPlane * 0.65, farPlane * 0.98, dist);
    float fogFactor = saturate(max(expFog * 0.72, borderFog));
    if (fogFactor <= 0.001) return sceneColor;

    vec3 fogCol = vec3(0.045, 0.032, 0.085) * float(END_NEBULA_BRIGHTNESS);
    return mix(sceneColor, fogCol, fogFactor);
}

#endif
