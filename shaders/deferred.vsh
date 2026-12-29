#version 330 compatibility
#define DIMENSION_OVERWORLD
#define AMBER_SKY_VERTEX
#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/atmosphere/night.glsl"
uniform float frameTimeCounter;
out vec2 vTexCoord;

void main() {
    initNight(frameTimeCounter);
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    gl_Position = gl_ProjectionMatrix * (gl_ModelViewMatrix * gl_Vertex);
}
