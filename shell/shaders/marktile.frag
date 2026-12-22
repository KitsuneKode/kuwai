#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float corner;
    float hair;
    vec4 tone;
    float light;
    float rim;
};

float squircle(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - (b - vec2(r));
    vec2 u = max(q, 0.0) / r;
    float l = pow(pow(u.x, 2.7) + pow(u.y, 2.7), 1.0 / 2.7);
    return (l - 1.0) * r + min(max(q.x, q.y), 0.0);
}

void main() {
    vec2 s = max(size, vec2(2.0));
    vec2 p = qt_TexCoord0 * s;
    vec2 h = s * 0.5;
    float r = max(corner * min(s.x, s.y), 1.0);
    float d = squircle(p - h, h, r);
    float w = max(fwidth(d), 0.0001);
    float cover = 1.0 - smoothstep(-w, 0.0, d);
    vec2 t = qt_TexCoord0;

    vec3 base = tone.rgb / max(tone.a, 0.0001);
    vec2 g = (t - vec2(0.5, -0.12)) / vec2(0.78, 0.62);
    float glow = exp(-dot(g, g) * 1.35);
    vec3 body = mix(base, vec3(1.0), 0.27 * glow * light);
    body *= 1.0 - 0.12 * smoothstep(0.45, 1.0, t.y) * light;

    float ring = smoothstep(-hair - w, -hair, d);
    float top = 1.0 - smoothstep(0.0, 0.42, t.y);
    float middle = 1.0 - abs(t.x - 0.5) * 1.1;
    float lit = mix(0.13, 0.50 * middle, top * top) * light + rim;
    body = mix(body, vec3(1.0), ring * clamp(lit, 0.0, 0.8));

    fragColor = vec4(body * cover, cover) * qt_Opacity;
}
