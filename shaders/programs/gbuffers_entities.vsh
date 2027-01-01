#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/space.glsl"

in vec4 at_tangent;

uniform mat4 gbufferModelViewInverse;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out mat3 vTBNWorld;
out vec3 vEntityViewPos;

void main() {
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vLmCoord  = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    vColor    = gl_Color;

    vec3 Nworld = safeNormalize(mat3(gbufferModelViewInverse) * (gl_NormalMatrix * gl_Normal));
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

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vEntityViewPos = viewPos.xyz;
    vec4 clipPos = gl_ProjectionMatrix * viewPos;
    #if TAA_ENABLED == 1
        clipPos.xy += getTaaJitterNdc(frameCounter, vec2(viewWidth, viewHeight)) * clipPos.w;
    #endif
    gl_Position = clipPos;
}
