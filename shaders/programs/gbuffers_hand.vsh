#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"

in vec4 at_tangent;
uniform mat4 gbufferModelViewInverse;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vNormalWorld;

void main() {
    vTexCoord    = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vLmCoord     = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    vColor       = gl_Color;
    vNormalWorld = safeNormalize(mat3(gbufferModelViewInverse) * (gl_NormalMatrix * gl_Normal));
    // Intentionally unjittered so first-person hand/tools stay razor-sharp under TAA
    gl_Position  = gl_ProjectionMatrix * (gl_ModelViewMatrix * gl_Vertex);
}
