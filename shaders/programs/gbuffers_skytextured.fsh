/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    // Discard vanilla pixelated sun/moon/end sky; rendered procedurally in deferred.fsh
    discard;
    outColor = vec4(0.0);
}
