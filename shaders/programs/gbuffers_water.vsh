#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/space.glsl"
#include "/lib/materials/block_ids.glsl"

in vec4 mc_Entity;

uniform vec3 cameraPosition;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferModelView;
uniform float frameTimeCounter;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vViewPos;
out vec3 vFeetPos;
out vec3 vGeoNormalWorld;
flat out int vMatId;

void main() {
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vLmCoord  = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    vColor    = gl_Color;
    int rawId = int(mc_Entity.x + 0.5);
    vMatId = classifyBlockId(rawId);
    #if AUTO_PBR == 1 && BLOCK_RELIEF > 0
        // Sodium can submit fine wires to the translucent terrain pass.
        if (rawId == MC_BLOCK_MECHANISM) vMatId = SURFACE_MECHANISM;
    #endif

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec4 feetPos = gbufferModelViewInverse * viewPos;

    // Gentle vertical wave bob on water surface vertices
    if (vMatId == MAT_WATER) {
        vec3 wp = feetPos.xyz + cameraPosition;
        float bob = sin(wp.x * 1.4 + frameTimeCounter * 2.2) * cos(wp.z * 1.3 + frameTimeCounter * 1.8) * 0.025 * float(WATER_WAVE_STRENGTH);
        feetPos.y += bob;
        viewPos = gbufferModelView * feetPos;
    }

    vFeetPos = feetPos.xyz;
    vViewPos = viewPos.xyz;
    vGeoNormalWorld = safeNormalize(mat3(gbufferModelViewInverse) * (gl_NormalMatrix * gl_Normal));

    vec4 clipPos = gl_ProjectionMatrix * viewPos;
    #if TAA_ENABLED == 1
        clipPos.xy += getTaaJitterNdc(frameCounter, vec2(viewWidth, viewHeight)) * clipPos.w;
    #endif
    gl_Position = clipPos;
}
