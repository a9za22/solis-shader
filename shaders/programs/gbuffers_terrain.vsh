#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/space.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/materials/waving.glsl"

in vec4 mc_Entity;
in vec2 mc_midTexCoord;
in vec4 at_tangent;

uniform vec3 cameraPosition;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferModelView;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

out vec2 vTexCoord;
out vec2 vMidTexCoord;
out vec2 vTileHalfSize;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vViewPos;
out mat3 vTBNWorld;
flat out int vMatId;

void main() {
    vTexCoord    = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vMidTexCoord = mc_midTexCoord;
    vTileHalfSize = abs(vTexCoord - mc_midTexCoord);
    vLmCoord     = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    vColor       = gl_Color;
    vMatId       = classifyTerrainId(int(mc_Entity.x + 0.5));

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec4 feetPos = gbufferModelViewInverse * viewPos;

    if (vMatId == MAT_GRASS_PLANT || vMatId == MAT_LEAVES) {
        vec3 worldPos = feetPos.xyz + cameraPosition;
        feetPos.xyz += computeWavingOffset(worldPos, vTexCoord, mc_midTexCoord, vMatId, frameTimeCounter, rainStrength);
        viewPos = gbufferModelView * feetPos;
    }

    vViewPos = viewPos.xyz;

    // Build World-Space TBN matrix with NaN-safe orthogonal fallback for modded blocks
    vec3 Nview = safeNormalize(gl_NormalMatrix * gl_Normal);
    vec3 Nworld = safeNormalize(mat3(gbufferModelViewInverse) * Nview);
    vec3 rawT = mat3(gbufferModelViewInverse) * (gl_NormalMatrix * at_tangent.xyz);
    vec3 Tworld;
    if (dot(rawT, rawT) < 1e-4 || abs(dot(Nworld, safeNormalize(rawT))) > 0.99) {
        vec3 upRef = abs(Nworld.y) > 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
        Tworld = safeNormalize(cross(upRef, Nworld));
    } else {
        Tworld = safeNormalize(rawT - Nworld * dot(Nworld, rawT));
    }
    float handedness = at_tangent.w < 0.0 ? -1.0 : 1.0;
    vec3 Bworld = safeNormalize(cross(Nworld, Tworld)) * handedness;
    vTBNWorld = mat3(Tworld, Bworld, Nworld);

    vec4 clipPos = gl_ProjectionMatrix * viewPos;
    #if TAA_ENABLED == 1
        clipPos.xy += getTaaJitterNdc(frameCounter, vec2(viewWidth, viewHeight)) * clipPos.w;
    #endif
    gl_Position = clipPos;
}
