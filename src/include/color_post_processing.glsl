///////////////////////////////////////////////////////////
// VERTEX SHADER
///////////////////////////////////////////////////////////
#if SHADER_STAGE__VERTEX
in vec3 a_position;
in vec2 a_texcoord0;

out vec2 v_texcoord0;

void main() {
    v_texcoord0 = a_texcoord0;
    gl_Position = vec4(a_position.xy * 2.0 - 1.0, 0.0, 1.0);
}
#endif

///////////////////////////////////////////////////////////
// FRAGMENT SHADER
///////////////////////////////////////////////////////////
#if SHADER_STAGE__FRAGMENT
uniform vec4 ExposureCompensation;
uniform vec4 LuminanceMinMaxAndWhitePointAndMinWhitePoint;

SAMPLER2D(s_ColorTexture);
SAMPLER2D(s_PreExposureLuminance);
SAMPLER2D(s_AverageLuminance);
SAMPLER2D(s_CustomExposureCompensation);
SAMPLER2D(s_RasterizedColor);

#include "lib/common.glsl"

const float PURKINJE_LUM_MIN = -3.0;
const float PURKINJE_LUM_MAX = 4.0;
const float PURKINJE_FADE_END = -0.5;
const float PURKINJE_STRENGTH = 0.35;
const float PURKINJE_CURVE = 2.0;
const float PURKINJE_PIXEL_DARK_EV = -4.0;
const float PURKINJE_PIXEL_BRIGHT_EV = -0.5;

const vec3 SCOTOPIC_WEIGHTS = vec3(0.0, 0.62, 0.38);
const vec3 SCOTOPIC_TINT = vec3(0.55, 0.78, 1.0);

float purkinjeAdaptation(float adaptLuminance) {
    float ev = log2(max(adaptLuminance, EPS_5));
    float fadeEnd = min(PURKINJE_FADE_END, PURKINJE_LUM_MAX);
    float t = smoothstep(PURKINJE_LUM_MIN, fadeEnd, ev);
    return pow(1.0 - t, PURKINJE_CURVE);
}

float purkinjePixelMask(vec3 exposedColor) {
    float lum = max(dot(exposedColor, LUMA_REC709), EPS_5);
    float ev = log2(lum / MIDDLE_GRAY);
    return 1.0 - smoothstep(PURKINJE_PIXEL_DARK_EV, PURKINJE_PIXEL_BRIGHT_EV, ev);
}

vec3 applyPurkinje(vec3 color, float adaptation) {
    float amount = adaptation * purkinjePixelMask(color) * PURKINJE_STRENGTH;
    if (amount <= 0.0) return color;

    float scotopicLum = dot(color, SCOTOPIC_WEIGHTS);
    vec3 tint = SCOTOPIC_TINT / dot(SCOTOPIC_TINT, LUMA_REC709);
    vec3 rodColor = scotopicLum * tint;

    return mix(color, rodColor, amount);
}

// BSL-tuned warm filmic tonemapping & color grading
vec3 bslTonemap(vec3 color) {
    // 1. Warm golden sunlight balance & soft exposure boost
    color *= vec3(1.07, 1.01, 0.90) * 1.12;

    // 2. Smooth ACES filmic curve for soft shadows and clean highlights
    float a = 2.51;
    float b = 0.03;
    float c = 2.43;
    float d = 0.59;
    float e = 0.14;
    color = clamp((color * (a * color + b)) / (color * (c * color + d) + e), 0.0, 1.0);

    // 3. Gentle BSL saturation lift (keeps grass and skies vibrant)
    float luma = dot(color, LUMA_REC709);
    color = mix(vec3(luma), color, 1.14);

    // 4. Subtle contrast curve (prevents washed-out blacks)
    color = pow(clamp(color, 0.0, 1.0), vec3(0.97));

    return color;
}

in vec2 v_texcoord0;
out vec4 fragColor;

void main() {
    vec3 inputColor = texture(s_ColorTexture, v_texcoord0).rgb;
    inputColor = unExposeLighting(inputColor, texture(s_PreExposureLuminance, vec2(0.5)).r);

    float refLuminance = clamp(texture(s_AverageLuminance, vec2(0.5)).r,
        LuminanceMinMaxAndWhitePointAndMinWhitePoint.r,
        LuminanceMinMaxAndWhitePointAndMinWhitePoint.g);
    float exposure = (MIDDLE_GRAY / refLuminance) * ExposureCompensation.g;
    inputColor *= exposure;

    inputColor = applyPurkinje(inputColor, purkinjeAdaptation(refLuminance));

    vec4 overlayCol = texture(s_RasterizedColor, v_texcoord0);
    inputColor = mix(inputColor, overlayCol.rgb, overlayCol.a);

    vec3 outColor = bslTonemap(inputColor);
    outColor = clamp(outColor, 0.0, 1.0);

    fragColor = vec4(outColor, 1.0);
}
#endif //SHADER_STAGE__FRAGMENT
