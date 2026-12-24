#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140, binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec4 ink;
    vec4 tint;
    float level;
    float phase;
    float scan;
    float reach;
    float px;
};

float edge(float x, float swing, float speed, float shift) {
    return 0.68 + 0.32 * sin(x * swing + phase * speed + shift);
}

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * size;
    float x = p.x / (size.x * 0.5 * max(reach, 0.001));
    float bell = max(0.0, 1.0 - x * x);
    bell = bell * bell * (3.0 - 2.0 * bell);
    float thin = 0.75;
    float room = size.y * 0.5 - thin - px;
    float swell = room * level * bell;
    float top = swell * edge(x, 3.1, 1.0, 0.0);
    float low = swell * edge(x, 3.9, -0.8, 1.7);
    float crest = mix(-top, low, 0.5 + 0.5 * sin(x * 2.2 - phase * 0.6));
    float slope = 1.0 + 0.6 * level * bell;
    float line = clamp((thin * slope - abs(p.y - crest * 0.55)) / px + 0.5, 0.0, 1.0);
    float side = p.y < 0.0 ? top : low;
    float body = side <= px ? 0.0 : clamp((side - abs(p.y)) / px + 0.5, 0.0, 1.0);
    float deep = side <= px ? 0.0 : clamp(abs(p.y) / side, 0.0, 1.0);
    float veil = body * mix(0.5, 0.16, deep) * smoothstep(0.0, 2.0, side);
    float ends = 1.0 - smoothstep(0.7, 1.0, abs(x));
    float pass = scan < -1.5 ? 0.0 : exp(-pow((x - scan) * 3.2, 2.0));
    float lit = clamp(max(smoothstep(0.02, 0.2, level), pass), 0.0, 1.0);
    vec4 paint = mix(ink, tint, lit);
    float a = paint.a * max(line, veil) * ends;
    vec3 light = mix(paint.rgb, vec3(1.0), 0.45 * line * smoothstep(0.15, 0.8, level) * bell);
    fragColor = vec4(light * a, a) * qt_Opacity;
}
