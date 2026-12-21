#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/space.glsl"

uniform mat4 gbufferModelViewInverse;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vFeetPos;
out vec3 vGeoNormalWorld;

void main() {
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vLmCoord  = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    vColor    = gl_Color;

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec4 feetPos = gbufferModelViewInverse * viewPos;
    vFeetPos = feetPos.xyz;
    vGeoNormalWorld = safeNormalize(mat3(gbufferModelViewInverse) * (gl_NormalMatrix * gl_Normal));

    vec4 clipPos = gl_ProjectionMatrix * viewPos;
    #if TAA_ENABLED == 1
        clipPos.xy += getTaaJitterNdc(frameCounter, vec2(viewWidth, viewHeight)) * clipPos.w;
    #endif
    gl_Position = clipPos;
}
