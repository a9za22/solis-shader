#include "/lib/common/encoding.glsl"

out vec2 vLmCoord;
out vec4 vColor;

void main() {
    vLmCoord = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    vColor   = gl_Color;
    gl_Position = gl_ProjectionMatrix * (gl_ModelViewMatrix * gl_Vertex);
}
