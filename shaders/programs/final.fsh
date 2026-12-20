#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/post/tonemap.glsl"

uniform sampler2D colortex0;
uniform ivec2 eyeBrightnessSmooth;
uniform float viewWidth;
uniform float viewHeight;
uniform float blindness;
uniform float darknessFactor;
uniform int frameCounter;

in vec2 vTexCoord;

layout(location = 0) out vec4 fragColor;

void main() {
    vec2 texel = 1.0 / vec2(viewWidth, viewHeight);
    vec3 hdr = texture(colortex0, vTexCoord).rgb;

    // Optional CAS micro-sharpening restores crisp 16x block detail after TAA
    #if TAA_ENABLED == 1
        hdr = applyMicroSharpen(colortex0, vTexCoord, texel, hdr, float(SHARPEN_STRENGTH));
    #endif

    // Smooth human-eye auto-exposure using Iris temporally smoothed light level
    float exposure = float(EXPOSURE_BIAS);
    #if AUTO_EXPOSURE == 1
        #if defined(DIMENSION_NETHER)
            exposure *= 1.15;
        #elif defined(DIMENSION_END)
            exposure *= 1.25;
        #else
            float eyeSky = float(eyeBrightnessSmooth.y) / 240.0;
            float eyeBlock = float(eyeBrightnessSmooth.x) / 240.0;
            float envLight = max(eyeSky, eyeBlock * 0.75);
            // Gently brighten caves & interiors, hold sunlit plains steady
            exposure *= mix(1.48, 0.96, smoothstep(0.05, 0.85, envLight));
        #endif
    #endif

    // Apply selected cinematic color grading preset (Default: 0 = Sunlit Natural)
    vec3 ldr = applySolisColorGrade(hdr, exposure);

    // Subtle natural camera lens vignette
    float vigAmt = float(VIGNETTE_STRENGTH);
    if (vigAmt > 0.001) {
        vec2 centered = vTexCoord * 2.0 - 1.0;
        float vig = 1.0 - dot(centered, centered) * (0.28 * vigAmt);
        ldr *= saturate(vig);
    }

    // Blindness / Warden Darkness status effects
    float statusDark = max(blindness * 0.88, darknessFactor * 0.82);
    ldr *= (1.0 - statusDark);

    // Linear -> sRGB with triangular 8-bit dither (eliminates sky gradient banding)
    vec3 srgb = linearToSrgb(ldr);
    float dither = (temporalIGN(gl_FragCoord.xy, frameCounter) - 0.5) / 255.0;
    srgb = saturate(srgb + vec3(dither));

    fragColor = vec4(srgb, 1.0);
}
