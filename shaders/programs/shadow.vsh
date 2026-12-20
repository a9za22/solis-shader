#include "/lib/settings.glsl"
#include "/lib/common/space.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/materials/waving.glsl"

in vec4 mc_Entity;
in vec2 mc_midTexCoord;

uniform vec3 cameraPosition;
uniform mat4 shadowModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform float frameTimeCounter;
uniform float rainStrength;

out vec2 vTexCoord;
out vec4 vColor;
flat out int vMatId;

void main() {
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vColor    = gl_Color;
    vMatId    = classifyBlockId(int(mc_Entity.x + 0.5));

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec4 feetPos = shadowModelViewInverse * viewPos;

    // Apply matching foliage wind displacement so shadows sway cleanly with leaves/grass
    if (vMatId == MAT_GRASS_PLANT || vMatId == MAT_LEAVES) {
        vec3 worldPos = feetPos.xyz + cameraPosition;
        feetPos.xyz += computeWavingOffset(worldPos, vTexCoord, mc_midTexCoord, vMatId, frameTimeCounter, rainStrength);
    }

    vec4 clipPos = shadowProjection * (shadowModelView * feetPos);
    clipPos.xyz = distortShadowClip(clipPos.xyz / max(clipPos.w, 1e-6)) * clipPos.w;
    gl_Position = clipPos;
}
