/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    // Vanilla clouds replaced by multi-layer volumetric clouds in composite1.fsh
    discard;
    outColor = vec4(0.0);
}
