#include "/programs/atmosphere.glsl"
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;
void main() {
    outColor = vec4(solisAtmosphere(texelFetch(depthtex0, ivec2(gl_FragCoord.xy), 0).r), 1.0);
}
