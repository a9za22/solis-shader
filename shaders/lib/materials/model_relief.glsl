#ifndef SOLIS_MODEL_RELIEF_GLSL
#define SOLIS_MODEL_RELIEF_GLSL
#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/materials/block_ids.glsl"

// Separate texture sheets do not supply reliable sprite bounds. Use a small,
// continuous within-texel roll. Never sample outside a chest, sign or banner
// face to build this detail. Slopes vanish on the border and at the centre.
vec2 modelReliefSlope(vec2 texelUV, vec2 du, vec2 dv, float dist, int id, float pigment) {
    #if AUTO_PBR == 1 && BLOCK_RELIEF > 0
        float footprint = max(length(du),length(dv));
        float amount = float(BLOCK_RELIEF)*min(1.,float(AUTO_NORMAL_STRENGTH)*2.5);
        amount *= 1.-smoothstep(.2,.9,footprint);
        amount *= 1.-smoothstep(5.,13.,dist);
        vec2 p = fract(texelUV)-.5;
        vec2 turn = p*(1.-4.*p*p);
        vec2 ratio = vec2(.138);
        if (id == SURFACE_WOOL) {
            bool warp = mod(dot(floor(texelUV),vec2(1.)),2.)<.5;
            ratio = warp ? vec2(.34,.092) : vec2(.092,.34);
        } else if (id == SURFACE_JOINERY || id == SURFACE_PLANKS) {
            ratio = vec2(.109,.261);
        } else if (id == SURFACE_PATINA || id == SURFACE_MECHANISM) {
            ratio = vec2(.11);
        } else if (id == MAT_GLASS || id == MAT_ICE || id == MAT_GEL) {
            ratio = vec2(id == MAT_ICE ? .051 : (id == MAT_GEL ? .093 : .026));
        }
        return turn*ratio*(amount*mix(.64,1.,saturate(pigment)));
    #else
        return vec2(0.);
    #endif
}

// Reconstruct the face frame from signed UV derivatives. This also
// supports mirrored tiles and either side of a thin, rotated pane.
// Both tangent numerators include the determinant, so no division
// by a near-zero UV area is needed.
vec3 solisFaceNormal(vec3 base,vec3 tangentN,vec2 ux,vec2 uy,vec3 px,vec3 py) {
    float det=ux.x*uy.y-ux.y*uy.x;
    vec3 t=(px*uy.y-py*ux.y)*sign(det);
    vec3 b=(py*ux.x-px*uy.x)*sign(det);
    t-=base*dot(base,t);
    vec3 c=cross(base,t);
    float q=dot(t,t);
    if (q<1e-25 || abs(dot(c,b))<1e-25) return base;
    vec3 world=(t*tangentN.x+c*(tangentN.y*sign(dot(c,b))))*inversesqrt(q)+base*tangentN.z;
    return safeNormalize(world);
}
#endif
