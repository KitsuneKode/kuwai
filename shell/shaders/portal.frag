#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 accent;
    vec2 size;
    vec2 center;
    float mode;
    float t;
    float radius;
};
layout(binding = 1) uniform sampler2D source;

const float PI = 3.14159265;

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 px = uv * size;
    vec4 tex = texture(source, uv);
    vec3 light = mix(vec3(1.0, 0.97, 0.92), accent.rgb, 0.22);
    float inside = 0.0;
    float glow = 0.0;

    if (mode < 0.5) {
        float d = length(px - center) - radius;
        float feather = 1.8 + 14.0 * (1.0 - t);
        inside = 1.0 - smoothstep(-feather, feather, d);
        float w = 7.0 + 18.0 * (1.0 - t);
        float rim = exp(-(d * d) / (2.0 * 2.4 * 2.4)) * 0.55;
        float halo = exp(-(d * d) / (2.0 * w * w)) * 0.75;
        glow = (rim + halo) * (1.0 - smoothstep(0.58, 1.0, t));
    } else if (mode < 1.5) {
        float open = t * (size.x * 0.5 + 28.0);
        float d = abs(px.x - center.x) - open;
        float feather = 1.2 + 20.0 * t;
        inside = 1.0 - smoothstep(-feather, feather, d);
        float w = 4.5 + 26.0 * t;
        float reach = 1.0 - 0.45 * abs(uv.y - 0.5) * 2.0;
        float seam = exp(-(d * d) / (2.0 * 2.2 * 2.2)) * 0.48;
        float wash = exp(-(d * d) / (2.0 * w * w)) * 0.55;
        glow = (seam + wash) * sin(PI * clamp(t * 1.12, 0.0, 1.0)) * reach;
    } else if (mode < 2.5) {
        inside = t;
    } else {
        float r = length(px - center) / max(length(size * 0.5), 1.0);
        float th = 1.16 - 1.20 * t;
        inside = smoothstep(th - 0.16, th + 0.04, r);
    }

    vec3 rgb = tex.rgb * inside + light * glow;
    float alpha = clamp(tex.a * inside + glow * 0.55, 0.0, 1.0);
    fragColor = vec4(rgb, alpha) * qt_Opacity;
}
