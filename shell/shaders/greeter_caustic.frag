#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec2 notch;
    float time;
    float strength;
};

const float DEPTH = 5.0;

vec3 wave(vec2 x, vec2 k, float amp, float speed, float phase) {
    float th = dot(k, x) - speed * time + phase;
    float s = sin(th) * amp;
    return vec3(-s * k.x * k.x, -s * k.y * k.y, -s * k.x * k.y);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 px = uv * size;
    vec2 x = px / max(size.y, 1.0) * 9.0;

    vec3 h = wave(x, vec2(1.10, 1.85), 0.055, 0.55, 0.0);
    h += wave(x, vec2(-1.62, 1.30), 0.048, 0.47, 1.7);
    h += wave(x, vec2(2.35, 0.70), 0.032, 0.71, 4.1);
    h += wave(x, vec2(-0.85, 2.60), 0.027, 0.63, 2.6);

    float jxx = 1.0 + DEPTH * h.x;
    float jyy = 1.0 + DEPTH * h.y;
    float jxy = DEPTH * h.z;
    float det = jxx * jyy - jxy * jxy;
    float focus = 1.0 / (abs(det) + 0.18);
    float light = smoothstep(2.2, 5.0, focus);

    vec2 d = (px - notch) / max(size.y, 1.0);
    float fall = exp(-max(d.y, 0.0) * 2.2) * exp(-d.x * d.x * 1.4);
    float a = clamp(light * fall * strength, 0.0, 1.0);
    fragColor = vec4(vec3(a), a) * qt_Opacity;
}
