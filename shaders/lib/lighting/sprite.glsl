// Keep the particle light response consistent across both Iris stages.
vec3 solisSpriteLighting(vec3 albedo, vec2 lm, float sunAngle, float rainStrength) {
    #if defined(DIMENSION_NETHER)
        vec3 skyLight = vec3(0.42, 0.16, 0.10);
    #elif defined(DIMENSION_END)
        vec3 skyLight = vec3(0.24, 0.20, 0.36);
    #else
        float dayFactor = smoothstep(-0.08, 0.18, sin(sunAngle * TAU));
        vec3 daySky   = mix(vec3(1.15, 1.08, 0.96), vec3(0.55, 0.60, 0.68), rainStrength);
        vec3 nightSky = vec3(0.06, 0.09, 0.16);
        vec3 skyLight = mix(nightSky, daySky, dayFactor) * (0.20 + 0.80 * pow2(lm.y));
    #endif

    vec3 blockLight = vec3(1.0, 0.60, 0.25) * pow2(lm.x) * 1.4;
    vec3 lit = albedo * (skyLight + blockLight + vec3(0.04));
    return lit;
}
