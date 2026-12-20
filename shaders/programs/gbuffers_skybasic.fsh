in vec4 vColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    // Procedural physical sky / Nether / End replaces sky in deferred.fsh
    outColor = vec4(0.0, 0.0, 0.0, 1.0);
}
