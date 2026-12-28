#ifndef SOLIS_SKY_OVERWORLD_GLSL
#define SOLIS_SKY_OVERWORLD_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

#ifdef AMBER_GALACTIC_SKY
    // The composite pass binds its own 3D cloud volume in this slot.
    uniform sampler2D colortex9;
#endif
uniform int moonPhase; // Iris, 0 = full, 4 = new.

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
    #if SOLIS_RADIANCE > 0
        // Prefer honey-coloured low light to a white veil on the horizon.
        float amber = exp2(-pow2((elev - 0.10) * 4.8)) * (1.0 - rain);
        sunCol *= mix(vec3(1.0), vec3(1.04,0.89,0.69), amber);
    #endif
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
    vec3 ambient = mix(groundBounce, zenith, pow(upFactor, 0.72));
    #if SOLIS_RADIANCE > 0
        // Low-elevation ambient light on vertical surfaces and a small ground bounce.
        // The caller still applies the sky visibility and AO, including in caves.
        float vertical = 1.0 - abs(normalWorld.y);
        vec3 horizonFill = mix(vec3(0.010,0.015,0.026),vec3(0.050,0.067,0.084),dayWeight);
        horizonFill += sunsetWeight * vec3(0.055,0.022,0.012);
        ambient += horizonFill * ((0.32 + 0.68 * vertical) * (1.0 - rain * 0.68));
    #endif
    return ambient;
}

// Procedural sharp starry night sky + subtle Milky Way band
vec3 evaluateStars(vec3 rayDir, float nightWeight, float time) {
    if (nightWeight <= 0.01 || rayDir.y <= 0.0) return vec3(0.0);

    vec3 dir = safeNormalize(rayDir);
    dir.xz = rot2D(time * 0.0015) * dir.xz;

    #if SOLIS_RADIANCE > 0
        vec3 starGrid = dir * 168.0;
    #else
        vec3 starGrid = dir * 240.0;
    #endif
    vec3 cell = floor(starGrid);
    vec3 local = fract(starGrid) - 0.5;
    vec3 rnd = hash33(cell);

    float star = 0.0;
    #if SOLIS_RADIANCE > 0
        // Jitter stays inside the cell, including the soft boundary of bright stars.
        // A small independent core and halo survive low-resolution temporal resolve.
        if (rnd.x > 0.944) {
            float power = saturate((rnd.x - 0.944) * (1.0/0.056));
            vec3 center = (vec3(fract(rnd.y*31.71+rnd.z*17.9),rnd.yz) - 0.5) * 0.47;
            vec3 delta = local - center;
            float r2 = dot(delta,delta);
            float core = exp2(-r2 * mix(255.0,72.0,power*power));
            float halo = exp2(-r2 * 52.0) * (0.155 * pow4(power));
            float fade = 1.0 - smoothstep(0.045,0.0676,r2);
            float twinkle = 0.94 + 0.06 * sin(time*(1.4 + rnd.y*2.6) + rnd.z*TAU);
            star = (core + halo) * fade * twinkle * (0.065 + power * power * 2.85);
        }
    #else
    if (rnd.x > 0.966) {
        vec3 center = (rnd - 0.5) * 0.65;
        float dist = length(local - center);
        float twinkle = 0.78 + 0.22 * sin(time * (2.5 + rnd.y * 5.0) + rnd.z * TAU);
        star = (1.0 - smoothstep(0.02, 0.16, dist)) * twinkle * pow(saturate((rnd.x - 0.966) / 0.034), 1.4);
    }

    #endif
    vec3 starTint = mix(vec3(0.72, 0.86, 1.0), vec3(1.0, 0.86, 0.68), rnd.y);

    float band = exp(-pow2(dot(dir, safeNormalize(vec3(0.35, 0.45, -0.82))) * 4.5));
    float mwNoise;
    float stardust = 0.46;
    float obscured = 0.0;
    #ifdef AMBER_GALACTIC_SKY
        // Smooth spherical coordinates keep the band continuous over the seam.
        // The high and low bytes together preserve the original fine luminance.
        if (all(equal(textureSize(colortex9,0),ivec2(4096,1024)))) {
            vec3 pole = normalize(vec3(0.35,0.45,-0.82));
            vec3 side = normalize(cross(pole,vec3(0,1,0)));
            vec3 apex = cross(side,pole);
            float latitude = asin(clamp(dot(dir,pole),-1.0,1.0));
            vec2 lon = vec2(dot(dir,side), dot(dir,apex));
            float longitude = dot(lon,lon)>1e-8 ? atan(lon.y,lon.x) : 0.0;
            vec2 uv = vec2(longitude/TAU,clamp(latitude/1.6,-0.4995,0.4995))+0.5;
            vec4 radiance = textureLod(colortex9,uv,0.0);
            mwNoise = dot(radiance.rg,vec2(256.0,1.0)/257.0);
            stardust = radiance.b;
            obscured = radiance.a;
        } else
    #endif
    {
        mwNoise = fbm3D(dir * 5.5 + vec3(1.2, 3.4, 2.1), 4);
    }
    vec3 milkyWay = vec3(0.028, 0.044, 0.095) * band * smoothstep(0.32, 0.72, mwNoise);

    #if SOLIS_RADIANCE > 0
        // Use the existing four-octave field for a soft dust lane along the band.
        // A narrow core and a broad scattering layer share the same four
        // octaves. Both are fixed in star space as the sky turns.
        float cloudlet = smoothstep(0.36,0.69,mwNoise);
        float dust = 1.0 - pow4(band) * (1.0 - cloudlet) * 0.55;
        vec3 nebulosity = mix(vec3(0.012,0.027,0.072),vec3(0.081,0.047,0.092),cloudlet);
        float lane = pow4(band);
        float pearl = smoothstep(0.47,0.75,mwNoise);
        vec3 coreLight = mix(vec3(0.010,0.055,0.097),vec3(0.19,0.12,0.072),pearl);
        milkyWay = (milkyWay + nebulosity * (band * band * (0.35 + cloudlet))
                   + coreLight * (lane * (0.12 + pearl))) * dust;
        float dustLight = max(0.0,stardust-0.27);
        milkyWay = milkyWay * (0.38 + 1.36*stardust) * (1.0-0.72*obscured)
                 + vec3(0.11,0.15,0.24) * (dustLight*dustLight*lane*1.9);
        star *= 1.0 + 1.3*band;
    #endif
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

    float cosSun = dot(rd, sunDir);
    // At night the daylight term has exactly zero weight.
    vec3 daySky = vec3(0.0);
    if (sunH > -0.12) {
    float viewOptical = 1.0 / (up + 0.11 * pow(max(up * 57.3 + 2.5, 1.0), -1.2));
    viewOptical = min(viewOptical, 13.0);

    vec3 betaR = vec3(0.14, 0.36, 0.96);
    vec3 betaM = vec3(0.18, 0.16, 0.14);

    float rPhase = phaseRayleigh(cosSun);
    float mPhase = phaseHG(cosSun, 0.78) * 0.72 + phaseHG(cosSun, 0.94) * 0.28;

    float sunAirMass = 1.0 / (max(sunH, 0.02) + 0.14);
    vec3 sunExt = exp(-vec3(0.070, 0.155, 0.35) * min(sunAirMass, 11.0));

    // Crisp deep blue Rayleigh dome + clean warm Mie sun aureole (never washed-out milky white)
    vec3 rayleighScatter = betaR * (1.0 - exp(-betaR * viewOptical * 0.56)) * (0.42 + 0.88 * rPhase);
    vec3 mieScatter = betaM * (1.0 - exp(-0.10 * viewOptical)) * (0.14 + 0.92 * mPhase);

    #if COLOR_STYLE == 0
        // Crystal-clear azure zenith with airy bright horizon
        vec3 zenithRich = mix(vec3(0.14, 0.38, 0.96), vec3(0.06, 0.24, 0.82), pow(up, 0.55));
        daySky = (rayleighScatter * vec3(0.95, 1.18, 1.48) + mieScatter * vec3(1.30, 1.06, 0.80)) * (1.55 * sunExt + vec3(0.06, 0.14, 0.34));
        daySky = mix(daySky, zenithRich * 1.15, pow(up, 0.75) * 0.38);
    #elif COLOR_STYLE == 3
        daySky = (rayleighScatter * vec3(0.82, 0.90, 0.98) + mieScatter * vec3(0.86, 0.88, 0.92)) * (1.15 * sunExt + vec3(0.10, 0.14, 0.20));
    #else
        daySky = (rayleighScatter * vec3(0.96, 1.12, 1.38) + mieScatter * vec3(1.32, 0.98, 0.74)) * (1.42 * sunExt + vec3(0.06, 0.12, 0.28));
    #endif

    }
    // Rich golden-rose sunset/sunrise belt
    float horizonBelt = exp(-up * 6.0);
    float sunAzimuth = pow(saturate(cosSun * 0.5 + 0.5), 2.4);
    vec3 twilightGlow = mix(vec3(0.42, 0.24, 0.55), vec3(1.85, 0.62, 0.20), sunAzimuth) * horizonBelt * sunsetWeight * 1.15;

    // Deep starry night dome
    vec3 nightBase = mix(vec3(0.012, 0.024, 0.056), vec3(0.003, 0.007, 0.022), pow(up, 0.55));
    float cosMoon = dot(rd, moonDir);
    vec3 moonGlow = vec3(0.18, 0.30, 0.58) * (phaseHG(cosMoon, 0.80) * 0.45 + 0.03) * nightWeight;

    #if SOLIS_RADIANCE > 0
        float zenithNight = smoothstep(0.02,0.82,up);
        nightBase *= mix(vec3(1.03,1.23,1.40),vec3(0.62,0.81,1.10),zenithNight);
        // Separate the cool lunar silver from the warm horizon.
        moonGlow *= vec3(0.90,1.07,1.13);
    #endif
    vec3 sky = mix(nightBase + moonGlow, daySky, dayWeight) + twilightGlow;

    #if SOLIS_RADIANCE > 0
        // Two angular layers: warm aerosol near the setting sun and violet above.
        float lowSun = exp2(-pow2((sunH - 0.045) * 6.8)) * (1.0 - rain);
        float facing = pow4(saturate(0.5 + 0.5 * cosSun));
        float band = exp2(-pow2((up - 0.105) * 6.4));
        float film = lowSun * (SOLIS_RADIANCE == 2 ? 1.35 : 0.93);
        // Leave headroom for the solar aureole and deepen the clear upper sky.
        float clear = dayWeight * (1.0 - rain);
        float dome = smoothstep(0.04, 0.68, up);
        sky *= mix(vec3(1.0), vec3(0.48, 0.67, 0.92), clear * dome);
        sky *= exp2(-film * (vec3(0.46, 1.06, 1.48) + dome * vec3(1.55, 0.50, -0.52)));
        sky *= 1.0 - film * band * vec3(0.04, 0.15, 0.32);
        sky += film * (vec3(0.98, 0.235, 0.028) * (band * facing)
             + vec3(0.18, 0.02, 0.10) * exp2(-pow2((up - 0.24) * 5.8)));
        float goldenHour = exp2(-pow2((sunH - 0.12) * 4.8)) * (1.0 - rain);
        float colorScale = SOLIS_RADIANCE == 2 ? 1.22 : 1.0;
        // Smoothly vary the red horizon through a rose band into cooler upper air.
        float rose = exp2(-pow2((up - 0.255) * 6.3));
        sky *= mix(vec3(1.0), vec3(0.93,0.77,0.62), goldenHour * facing);
        sky += vec3(0.20,0.043,0.059) * (goldenHour * rose * colorScale);
        sky += vec3(0.030,0.046,0.155) * (goldenHour * dome * (1.0 - 0.6*facing));
        float belt = exp2(-pow2((up - 0.12)*10.8)) * (1.0-facing);
        sky += vec3(0.15,0.039,0.098) * (belt * goldenHour);
        // Luminous peach toward the sun, lavender in the upper afterglow.
        float afterglow = lowSun * (1.0-smoothstep(0.095,0.47,up));
        sky += (vec3(0.158,0.049,0.011)*facing + vec3(0.041,0.012,0.064)*(1.0-facing))
             * afterglow * smoothstep(-0.19,0.015,sunH);
        // A soft shoulder on the aerosol peak retains the separation of the solar disk.
        float haze = max(0.0,luminance(sky)-0.68);
        sky /= 1.0 + haze * (0.19 * goldenHour + 0.045 * clear);
    #endif
    if (rd.y < 0.0) {
        vec3 groundTint = mix(vec3(0.008, 0.012, 0.022), vec3(0.24, 0.32, 0.38), dayWeight);
        sky = mix(sky, groundTint, (1.0 - smoothstep(-0.22, 0.0, rd.y)));
    }

    vec3 stormSky = mix(vec3(0.018, 0.024, 0.036), vec3(0.26, 0.31, 0.38), dayWeight) * mix(1.15, 0.68, pow(up, 0.6));
    sky = mix(sky, stormSky, rain * 0.82);

    if (includeCelestial) {
        float starMask = nightWeight * (1.0 - rain * 0.95);
        #if SOLIS_RADIANCE > 0
            starMask *= 1.0 - 0.98*smoothstep(0.90,0.9997,cosMoon);
        #endif
        sky += evaluateStars(rd, starMask, time);

        // Small angular cores with separate atmospheric aureoles. Chord
        // distances stay accurate even near the centre. Keep irradiance
        // independent of the disc profile for terrain, clouds and water.
        if (sunH > -0.06) {
            vec3 ds = rd - sunDir;
            float d2 = dot(ds, ds);
            float limb = 1.0 - smoothstep(0.000082, 0.000139, d2);
            float mu = sqrt(saturate(1.0 - d2 * 8800.0));
            float aureole = 0.095 * exp2(-d2 * 110.0) + 0.54 / (1.0 + 3300.0*d2);
            vec3 flux = getSunIrradiance(sunDir, rain);
            sky += flux * (limb * (3.8 + 2.4*mu) + aureole) * (1.0 - rain * 0.92);
        }

        if (moonDir.y > -0.06 && nightWeight > 0.02) {
            vec3 dm = rd - moonDir;
            float radius = 0.0135;
            float r2 = dot(dm,dm) / (radius*radius);
            if (r2 < 1.18) {
                // Tangent follows the orbit, so the maria stay fixed on the
                // visible hemisphere at culmination and across phase changes.
                float rot = radians(sunPathRotation);
                vec3 axis = vec3(0.0, sin(rot), cos(rot));
                vec3 east = cross(axis,moonDir);
                if (dot(east,east) < 0.001) east = cross(vec3(1,0,0),moonDir);
                east = safeNormalize(east);
                vec2 uv = vec2(dot(dm,east),dot(dm,cross(moonDir,east))) / radius;
                float z = sqrt(max(0.0,1.0-r2));
                float phase = float(moonPhase & 7) * (PI * 0.25);
                float diffuse = z*cos(phase) - uv.x*sin(phase);
                float lit = smoothstep(-0.06,0.08,diffuse);
                float mask = 1.0 - smoothstep(0.84,1.16,r2);
                float terrain = fbm3D(vec3(uv*2.7,7.85),3);
                float albedo = mix(0.48,1.0,smoothstep(0.27,0.59,terrain));
                vec3 lunar = vec3(0.86,0.925,1.0) * (albedo * (0.035 + lit*(0.86 + 0.84*z)));
                float visibility = nightWeight * smoothstep(-0.023,0.026,moonDir.y) * (1.0-rain*0.96);
                sky = mix(sky, lunar + 0.24 * sky, mask * visibility);
            }
        }
    }

    return max(sky, vec3(0.0));
}

#endif
