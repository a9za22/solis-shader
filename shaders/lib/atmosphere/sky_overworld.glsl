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

// Physical sun irradiance color by elevation (warm golden at horizon, crisp sunlit white-gold at noon)
vec3 getSunIrradiance(vec3 sunDir, float rain) {
    float elev = sunDir.y;
    float dayFade = smoothstep(-0.06, 0.08, elev);
    if (dayFade <= 0.001) return vec3(0.0);

    // Optical airmass approximation (Kasten & Young)
    float sinE = max(elev, 0.015);
    float airMass = 1.0 / (sinE + 0.15 * pow(max(sinE * 57.3 + 3.885, 1.0), -1.253));
    airMass = min(airMass, 18.0);

    // Rayleigh + Ozone + Mie extinction coefficients
    vec3 betaR = vec3(0.058, 0.135, 0.331);
    vec3 betaO = vec3(0.018, 0.024, 0.002);
    vec3 betaM = vec3(0.028);

    vec3 transmittance = exp(-(betaR + betaO + betaM) * airMass * 0.65);

    // Style-aware warmth calibration (Style 0 Sunlit Natural is bright & golden-clean)
    #if COLOR_STYLE == 0
        vec3 baseSun = vec3(1.05, 0.99, 0.91) * 5.2;
    #elif COLOR_STYLE == 1
        vec3 baseSun = vec3(1.06, 0.97, 0.88) * 4.8;
    #elif COLOR_STYLE == 2
        vec3 baseSun = vec3(1.02, 0.94, 0.85) * 4.4;
    #else
        vec3 baseSun = vec3(0.95, 0.97, 1.00) * 4.0;
    #endif

    vec3 sunCol = baseSun * transmittance * dayFade;
    sunCol *= mix(1.0, 0.16, rain);
    return sunCol;
}

// Cool silver-blue moonlight irradiance
vec3 getMoonIrradiance(vec3 moonDir, float rain) {
    float nightFade = smoothstep(-0.04, 0.12, moonDir.y);
    #if COLOR_STYLE == 2
        float scale = 0.22; // Deeper hardcore dark night
    #elif COLOR_STYLE == 0
        float scale = 0.42; // Readable crisp moonlit night
    #else
        float scale = 0.34;
    #endif
    vec3 moonCol = vec3(0.46, 0.62, 0.95) * (scale * nightFade);
    return moonCol * mix(1.0, 0.28, rain);
}

// Hemispheric sky ambient (top sky + warm bounced horizon)
vec3 getSkyAmbient(vec3 normalWorld, vec3 sunDir, float rain) {
    float sunH = sunDir.y;
    float dayWeight = smoothstep(-0.12, 0.22, sunH);
    float sunsetWeight = exp(-pow2((sunH - 0.03) * 8.5));

    #if COLOR_STYLE == 0
        vec3 dayZenith  = vec3(0.26, 0.56, 1.05) * 0.92;
        vec3 dayHorizon = vec3(0.68, 0.82, 0.96) * 0.88;
    #elif COLOR_STYLE == 3
        vec3 dayZenith  = vec3(0.28, 0.40, 0.56) * 0.72;
        vec3 dayHorizon = vec3(0.50, 0.57, 0.64) * 0.75;
    #else
        vec3 dayZenith  = vec3(0.24, 0.50, 0.96) * 0.82;
        vec3 dayHorizon = vec3(0.62, 0.74, 0.88) * 0.80;
    #endif

    vec3 sunsetAmb  = vec3(0.85, 0.44, 0.26) * 0.55;

    #if COLOR_STYLE == 2
        vec3 nightZenith = vec3(0.014, 0.022, 0.045);
        vec3 nightHoriz  = vec3(0.022, 0.032, 0.058);
    #else
        vec3 nightZenith = vec3(0.038, 0.062, 0.125);
        vec3 nightHoriz  = vec3(0.055, 0.080, 0.145);
    #endif

    vec3 zenith  = mix(nightZenith, dayZenith, dayWeight) + sunsetAmb * 0.35 * sunsetWeight;
    vec3 horizon = mix(nightHoriz, dayHorizon, dayWeight) + sunsetAmb * 0.85 * sunsetWeight;

    vec3 rainAmb = mix(vec3(0.04, 0.05, 0.07), vec3(0.32, 0.37, 0.43), dayWeight);
    zenith  = mix(zenith,  rainAmb * 0.85, rain * 0.80);
    horizon = mix(horizon, rainAmb * 1.10, rain * 0.80);

    float upFactor = saturate(normalWorld.y * 0.5 + 0.5);
    return mix(horizon * 0.65, zenith, pow(upFactor, 0.75));
}

// Procedural sharp starry night sky + subtle Milky Way band
vec3 evaluateStars(vec3 rayDir, float nightWeight, float time) {
    if (nightWeight <= 0.01 || rayDir.y < -0.05) return vec3(0.0);

    vec3 dir = safeNormalize(rayDir);
    // Rotate starfield gently over time
    dir.xz = rot2D(time * 0.0015) * dir.xz;

    vec3 starGrid = dir * 240.0;
    vec3 cell = floor(starGrid);
    vec3 local = fract(starGrid) - 0.5;
    vec3 rnd = hash33(cell);

    float star = 0.0;
    if (rnd.x > 0.968) {
        vec3 center = (rnd - 0.5) * 0.65;
        float dist = length(local - center);
        float twinkle = 0.78 + 0.22 * sin(time * (2.5 + rnd.y * 5.0) + rnd.z * TAU);
        star = smoothstep(0.16, 0.02, dist) * twinkle * pow(saturate((rnd.x - 0.968) / 0.032), 1.4);
    }

    vec3 starTint = mix(vec3(0.75, 0.86, 1.0), vec3(1.0, 0.86, 0.68), rnd.y);

    // Subtle Milky Way galactic band
    float band = exp(-pow2(dot(dir, safeNormalize(vec3(0.35, 0.45, -0.82))) * 4.5));
    float mwNoise = fbm3D(dir * 5.5 + vec3(1.2, 3.4, 2.1), 4);
    vec3 milkyWay = vec3(0.032, 0.048, 0.095) * band * smoothstep(0.32, 0.72, mwNoise);

    float horizonFade = smoothstep(0.0, 0.22, rayDir.y);
    return (starTint * star * 1.45 + milkyWay) * nightWeight * horizonFade;
}

// Full Physical Overworld Sky Dome (Rayleigh + Mie + Ozone + Sun/Moon/Stars)
vec3 evaluateOverworldSky(vec3 rayDir, vec3 sunDir, vec3 moonDir, float rain, float time, bool includeCelestial) {
    vec3 rd = safeNormalize(rayDir);
    float up = max(rd.y, 0.002);
    float sunH = sunDir.y;

    float dayWeight    = smoothstep(-0.14, 0.16, sunH);
    float nightWeight  = 1.0 - smoothstep(-0.12, 0.08, sunH);
    float sunsetWeight = exp(-pow2((sunH - 0.02) * 7.5));

    // Optical path length along view ray
    float viewOptical = 1.0 / (up + 0.12 * pow(max(up * 57.3 + 2.5, 1.0), -1.2));
    viewOptical = min(viewOptical, 14.0);

    vec3 betaR = vec3(0.16, 0.38, 0.92);
    vec3 betaM = vec3(0.22, 0.20, 0.18);

    float cosSun = dot(rd, sunDir);
    float rPhase = phaseRayleigh(cosSun);
    float mPhase = phaseHG(cosSun, 0.76) * 0.7 + phaseHG(cosSun, 0.92) * 0.3;

    // Extinction of sunlight reaching the scattering point
    float sunAirMass = 1.0 / (max(sunH, 0.02) + 0.15);
    vec3 sunExt = exp(-vec3(0.075, 0.165, 0.36) * min(sunAirMass, 12.0));

    // Scattering radiance
    vec3 rayleighScatter = betaR * (1.0 - exp(-betaR * viewOptical * 0.52)) * (0.45 + 0.85 * rPhase);
    vec3 mieScatter = betaM * (1.0 - exp(-0.18 * viewOptical)) * (0.25 + 1.65 * mPhase);

    #if COLOR_STYLE == 0
        // Bright, vivid azure zenith & airy golden horizon (Style D)
        vec3 daySky = (rayleighScatter * vec3(1.12, 1.24, 1.38) + mieScatter * vec3(1.20, 1.04, 0.84)) * (1.45 * sunExt + vec3(0.10, 0.18, 0.34));
    #elif COLOR_STYLE == 3
        // Nordic crisp desaturated atmospheric sky (Style C)
        vec3 daySky = (rayleighScatter * vec3(0.86, 0.92, 0.98) + mieScatter * vec3(0.88, 0.90, 0.92)) * (1.15 * sunExt + vec3(0.12, 0.16, 0.21));
    #else
        vec3 daySky = (rayleighScatter * vec3(1.05, 1.15, 1.30) + mieScatter * vec3(1.25, 0.98, 0.78)) * (1.35 * sunExt + vec3(0.08, 0.14, 0.28));
    #endif

    // Golden-violet twilight belt near horizon at sunrise/sunset
    float horizonBelt = exp(-up * 6.5);
    float sunAzimuth = pow(saturate(cosSun * 0.5 + 0.5), 2.5);
    vec3 twilightGlow = mix(vec3(0.45, 0.28, 0.52), vec3(1.45, 0.56, 0.22), sunAzimuth) * horizonBelt * sunsetWeight * 0.95;

    // Deep starry twilight/night dome
    vec3 nightBase = mix(vec3(0.018, 0.032, 0.068), vec3(0.005, 0.011, 0.028), pow(up, 0.55));
    float cosMoon = dot(rd, moonDir);
    vec3 moonGlow = vec3(0.20, 0.32, 0.58) * (phaseHG(cosMoon, 0.78) * 0.45 + 0.04) * nightWeight;

    vec3 sky = mix(nightBase + moonGlow, daySky, dayWeight) + twilightGlow;

    // Below-horizon ground reflection gradient
    if (rd.y < 0.0) {
        vec3 groundTint = mix(vec3(0.012, 0.016, 0.025), vec3(0.28, 0.34, 0.38), dayWeight);
        sky = mix(sky, groundTint, smoothstep(0.0, -0.22, rd.y));
    }

    // Overcast rain/storm desaturation
    vec3 stormSky = mix(vec3(0.022, 0.028, 0.038), vec3(0.28, 0.32, 0.37), dayWeight) * mix(1.15, 0.72, pow(up, 0.6));
    sky = mix(sky, stormSky, rain * 0.82);

    if (includeCelestial) {
        // Stars (attenuated by rain)
        sky += evaluateStars(rd, nightWeight * (1.0 - rain * 0.95), time);

        // Crisp glowing Sun Disc + Soft Corona
        if (sunH > -0.06) {
            float sunDisc = smoothstep(0.99935, 0.99972, cosSun);
            float sunHalo = pow(saturate(cosSun), 96.0) * 0.65;
            vec3 sunRadiant = getSunIrradiance(sunDir, rain) * 3.8;
            sky += sunRadiant * (sunDisc * 4.5 + sunHalo * 0.35) * (1.0 - rain * 0.92);
        }

        // Crisp Moon Disc with subtle lunar maria shading
        if (moonDir.y > -0.06 && nightWeight > 0.02) {
            float moonDisc = smoothstep(0.99945, 0.99978, cosMoon);
            if (moonDisc > 0.001) {
                float craters = 0.78 + 0.22 * fbm3D(rd * 95.0, 3);
                sky += vec3(0.92, 0.96, 1.05) * (moonDisc * craters * 2.2 * nightWeight * (1.0 - rain * 0.92));
            }
        }
    }

    return max(sky, vec3(0.0));
}

#endif
