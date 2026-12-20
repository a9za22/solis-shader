#ifndef SOLIS_SKY_OVERWORLD_GLSL
#define SOLIS_SKY_OVERWORLD_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

// Henyey-Greenstein scattering phase function
float phaseHG(float cosTheta, float g) {
    float g2 = g * g;
    float denom = max(1.0 + g2 - 2.0 * g * cosTheta, 1e-4);
    return (1.0 - g2) / (4.0 * PI * denom * sqrt(denom));
}

float phaseRayleigh(float cosTheta) {
    return (3.0 / (16.0 * PI)) * (1.0 + cosTheta * cosTheta);
}

// High-contrast sunlit irradiance (5x-6x brighter than sky ambient for crisp sculptural sunlight)
vec3 getSunIrradiance(vec3 sunDir, float rain) {
    float elev = sunDir.y;
    float dayFade = smoothstep(-0.04, 0.09, elev);
    if (dayFade <= 0.001) return vec3(0.0);

    float sinE = max(elev, 0.015);
    float airMass = 1.0 / (sinE + 0.15 * pow(max(sinE * 57.3 + 3.885, 1.0), -1.253));
    airMass = min(airMass, 18.0);

    vec3 betaR = vec3(0.056, 0.135, 0.335);
    vec3 betaO = vec3(0.018, 0.024, 0.002);
    vec3 betaM = vec3(0.022);

    vec3 transmittance = exp(-(betaR + betaO + betaM) * airMass * 0.62);

    #if COLOR_STYLE == 0
        vec3 baseSun = vec3(1.12, 1.02, 0.88) * 9.8; // Bright crisp golden sunlight
    #elif COLOR_STYLE == 1
        vec3 baseSun = vec3(1.12, 0.99, 0.86) * 9.0;
    #elif COLOR_STYLE == 2
        vec3 baseSun = vec3(1.06, 0.95, 0.84) * 8.2;
    #else
        vec3 baseSun = vec3(0.96, 0.98, 1.02) * 7.2;
    #endif

    vec3 sunCol = baseSun * transmittance * dayFade;
    sunCol *= mix(1.0, 0.14, rain);
    return sunCol;
}

// Cool silver-blue moonlight irradiance
vec3 getMoonIrradiance(vec3 moonDir, float rain) {
    float nightFade = smoothstep(-0.04, 0.12, moonDir.y);
    #if COLOR_STYLE == 2
        float scale = 0.20;
    #elif COLOR_STYLE == 0
        float scale = 0.45;
    #else
        float scale = 0.35;
    #endif
    vec3 moonCol = vec3(0.42, 0.60, 0.98) * (scale * nightFade);
    return moonCol * mix(1.0, 0.25, rain);
}

// Cool atmospheric sky ambient (calibrated below direct sun so shadows look deep & sculptural)
vec3 getSkyAmbient(vec3 normalWorld, vec3 sunDir, float rain) {
    float sunH = sunDir.y;
    float dayWeight = smoothstep(-0.12, 0.22, sunH);
    float sunsetWeight = exp(-pow2((sunH - 0.03) * 8.5));

    #if COLOR_STYLE == 0
        vec3 dayZenith  = vec3(0.20, 0.46, 0.98) * 0.56;
        vec3 dayHorizon = vec3(0.54, 0.72, 0.92) * 0.46;
    #elif COLOR_STYLE == 3
        vec3 dayZenith  = vec3(0.22, 0.34, 0.52) * 0.48;
        vec3 dayHorizon = vec3(0.42, 0.50, 0.58) * 0.44;
    #else
        vec3 dayZenith  = vec3(0.18, 0.42, 0.92) * 0.50;
        vec3 dayHorizon = vec3(0.48, 0.64, 0.84) * 0.42;
    #endif

    vec3 sunsetAmb = vec3(0.85, 0.40, 0.24) * 0.34;

    #if COLOR_STYLE == 2
        vec3 nightZenith = vec3(0.008, 0.014, 0.032);
        vec3 nightHoriz  = vec3(0.012, 0.020, 0.042);
    #else
        vec3 nightZenith = vec3(0.024, 0.044, 0.095);
        vec3 nightHoriz  = vec3(0.036, 0.058, 0.115);
    #endif

    vec3 zenith  = mix(nightZenith, dayZenith, dayWeight) + sunsetAmb * 0.35 * sunsetWeight;
    vec3 horizon = mix(nightHoriz, dayHorizon, dayWeight) + sunsetAmb * 0.85 * sunsetWeight;

    vec3 rainAmb = mix(vec3(0.025, 0.035, 0.052), vec3(0.24, 0.29, 0.36), dayWeight);
    zenith  = mix(zenith,  rainAmb * 0.82, rain * 0.80);
    horizon = mix(horizon, rainAmb * 1.05, rain * 0.80);

    float upFactor = saturate(normalWorld.y * 0.5 + 0.5);
    // Slight warm sunlit ground bounce on undersides for natural richness
    vec3 groundBounce = mix(horizon * 0.38, vec3(0.16, 0.18, 0.12) * dayWeight, 0.45);
    return mix(groundBounce, zenith, pow(upFactor, 0.72));
}

// Procedural sharp starry night sky + subtle Milky Way band
vec3 evaluateStars(vec3 rayDir, float nightWeight, float time) {
    if (nightWeight <= 0.01 || rayDir.y < -0.05) return vec3(0.0);

    vec3 dir = safeNormalize(rayDir);
    dir.xz = rot2D(time * 0.0015) * dir.xz;

    vec3 starGrid = dir * 240.0;
    vec3 cell = floor(starGrid);
    vec3 local = fract(starGrid) - 0.5;
    vec3 rnd = hash33(cell);

    float star = 0.0;
    if (rnd.x > 0.966) {
        vec3 center = (rnd - 0.5) * 0.65;
        float dist = length(local - center);
        float twinkle = 0.78 + 0.22 * sin(time * (2.5 + rnd.y * 5.0) + rnd.z * TAU);
        star = smoothstep(0.16, 0.02, dist) * twinkle * pow(saturate((rnd.x - 0.966) / 0.034), 1.4);
    }

    vec3 starTint = mix(vec3(0.72, 0.86, 1.0), vec3(1.0, 0.86, 0.68), rnd.y);

    float band = exp(-pow2(dot(dir, safeNormalize(vec3(0.35, 0.45, -0.82))) * 4.5));
    float mwNoise = fbm3D(dir * 5.5 + vec3(1.2, 3.4, 2.1), 4);
    vec3 milkyWay = vec3(0.028, 0.044, 0.095) * band * smoothstep(0.32, 0.72, mwNoise);

    float horizonFade = smoothstep(0.0, 0.22, rayDir.y);
    return (starTint * star * 1.65 + milkyWay) * nightWeight * horizonFade;
}

// Vivid Physical Overworld Sky Dome (Deep Azure Zenith -> Luminous Warm Horizon)
vec3 evaluateOverworldSky(vec3 rayDir, vec3 sunDir, vec3 moonDir, float rain, float time, bool includeCelestial) {
    vec3 rd = safeNormalize(rayDir);
    float up = max(rd.y, 0.002);
    float sunH = sunDir.y;

    float dayWeight    = smoothstep(-0.12, 0.16, sunH);
    float nightWeight  = 1.0 - smoothstep(-0.10, 0.08, sunH);
    float sunsetWeight = exp(-pow2((sunH - 0.02) * 7.5));

    float viewOptical = 1.0 / (up + 0.11 * pow(max(up * 57.3 + 2.5, 1.0), -1.2));
    viewOptical = min(viewOptical, 13.0);

    vec3 betaR = vec3(0.14, 0.36, 0.96);
    vec3 betaM = vec3(0.18, 0.16, 0.14);

    float cosSun = dot(rd, sunDir);
    float rPhase = phaseRayleigh(cosSun);
    float mPhase = phaseHG(cosSun, 0.78) * 0.72 + phaseHG(cosSun, 0.94) * 0.28;

    float sunAirMass = 1.0 / (max(sunH, 0.02) + 0.14);
    vec3 sunExt = exp(-vec3(0.070, 0.155, 0.35) * min(sunAirMass, 11.0));

    // Crisp deep blue Rayleigh dome + clean warm Mie sun aureole (never washed-out milky white)
    vec3 rayleighScatter = betaR * (1.0 - exp(-betaR * viewOptical * 0.56)) * (0.42 + 0.88 * rPhase);
    vec3 mieScatter = betaM * (1.0 - exp(-0.12 * viewOptical)) * (0.18 + 1.85 * mPhase);

    #if COLOR_STYLE == 0
        // Crystal-clear azure zenith with airy bright horizon
        vec3 zenithRich = mix(vec3(0.14, 0.38, 0.96), vec3(0.06, 0.24, 0.82), pow(up, 0.55));
        vec3 daySky = (rayleighScatter * vec3(0.95, 1.18, 1.48) + mieScatter * vec3(1.30, 1.06, 0.80)) * (1.55 * sunExt + vec3(0.06, 0.14, 0.34));
        daySky = mix(daySky, zenithRich * 1.15, pow(up, 0.75) * 0.38);
    #elif COLOR_STYLE == 3
        vec3 daySky = (rayleighScatter * vec3(0.82, 0.90, 0.98) + mieScatter * vec3(0.86, 0.88, 0.92)) * (1.15 * sunExt + vec3(0.10, 0.14, 0.20));
    #else
        vec3 daySky = (rayleighScatter * vec3(0.96, 1.12, 1.38) + mieScatter * vec3(1.32, 0.98, 0.74)) * (1.42 * sunExt + vec3(0.06, 0.12, 0.28));
    #endif

    // Rich golden-rose sunset/sunrise belt
    float horizonBelt = exp(-up * 6.0);
    float sunAzimuth = pow(saturate(cosSun * 0.5 + 0.5), 2.4);
    vec3 twilightGlow = mix(vec3(0.42, 0.24, 0.55), vec3(1.85, 0.62, 0.20), sunAzimuth) * horizonBelt * sunsetWeight * 1.15;

    // Deep starry night dome
    vec3 nightBase = mix(vec3(0.012, 0.024, 0.056), vec3(0.003, 0.007, 0.022), pow(up, 0.55));
    float cosMoon = dot(rd, moonDir);
    vec3 moonGlow = vec3(0.18, 0.30, 0.58) * (phaseHG(cosMoon, 0.80) * 0.45 + 0.03) * nightWeight;

    vec3 sky = mix(nightBase + moonGlow, daySky, dayWeight) + twilightGlow;

    if (rd.y < 0.0) {
        vec3 groundTint = mix(vec3(0.008, 0.012, 0.022), vec3(0.24, 0.32, 0.38), dayWeight);
        sky = mix(sky, groundTint, smoothstep(0.0, -0.22, rd.y));
    }

    vec3 stormSky = mix(vec3(0.018, 0.024, 0.036), vec3(0.26, 0.31, 0.38), dayWeight) * mix(1.15, 0.68, pow(up, 0.6));
    sky = mix(sky, stormSky, rain * 0.82);

    if (includeCelestial) {
        sky += evaluateStars(rd, nightWeight * (1.0 - rain * 0.95), time);

        if (sunH > -0.06) {
            float sunDisc = smoothstep(0.99935, 0.99972, cosSun);
            float sunHalo = pow(saturate(cosSun), 110.0) * 0.72;
            vec3 sunRadiant = getSunIrradiance(sunDir, rain) * 2.8;
            sky += sunRadiant * (sunDisc * 4.5 + sunHalo * 0.35) * (1.0 - rain * 0.92);
        }

        if (moonDir.y > -0.06 && nightWeight > 0.02) {
            float moonDisc = smoothstep(0.99945, 0.99978, cosMoon);
            if (moonDisc > 0.001) {
                float craters = 0.75 + 0.25 * fbm3D(rd * 95.0, 3);
                sky += vec3(0.92, 0.96, 1.05) * (moonDisc * craters * 2.4 * nightWeight * (1.0 - rain * 0.92));
            }
        }
    }

    return max(sky, vec3(0.0));
}

#endif
