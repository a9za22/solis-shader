#include "/lib/settings.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/space.glsl"

uniform int frameCounter;
uniform float viewWidth;
uniform float viewHeight;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;

void main() {
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vLmCoord = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    vColor = gl_Color;
    vec4 clip = gl_ProjectionMatrix * (gl_ModelViewMatrix * gl_Vertex);
    #if TAA_ENABLED == 1
        clip.xy += getTaaJitterNdc(frameCounter, vec2(viewWidth,viewHeight)) * clip.w;
    #endif
    gl_Position = clip;
}
