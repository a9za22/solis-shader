#include "/lib/common/encoding.glsl"

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform float frameTimeCounter;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out float vViewDist;

void main() {
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vLmCoord  = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    vColor    = gl_Color;

    vec4 feetPos = gbufferModelViewInverse * (gl_ModelViewMatrix * gl_Vertex);
    float phase = dot(feetPos.xyz + cameraPosition, vec3(0.45, 0.12, 0.38)) + frameTimeCounter * 1.4;
    vec2 windTilt = (vec2(0.10, 0.055) + vec2(sin(phase), cos(phase)) * 0.025) * feetPos.y;
    feetPos.xz += windTilt * smoothstep(0.25, 0.85, vLmCoord.y);

    vec4 tiltedView = gbufferModelView * feetPos;
    vViewDist = length(tiltedView.xyz);
    gl_Position = gl_ProjectionMatrix * tiltedView;
}
