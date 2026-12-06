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
    vec2 delta = px - center;
    float dist = length(delta);
    vec2 dir = dist > 0.001 ? delta / dist : vec2(0.0, 0.0);
    vec3 light = mix(vec3(1.0, 0.98, 0.94), accent.rgb, 0.34);
    vec4 tex = texture(source, uv);
    float inside = 0.0;
    float glow = 0.0;

    if (mode < 0.5) {
        float d = dist - radius;
        float feather = 1.8 + 14.0 * (1.0 - t);
        inside = 1.0 - smoothstep(-feather, feather, d);
        float w = 8.0 + 20.0 * (1.0 - t);
        float env = 1.0 - smoothstep(0.58, 1.0, t);
        float lens = exp(-(d * d) / (2.0 * w * w)) * env;
        vec2 refractUv = clamp(uv - dir * (lens * 0.012), vec2(0.0), vec2(1.0));
        tex = texture(source, refractUv);
        float rim = exp(-(d * d) / (2.0 * 2.6 * 2.6)) * 0.62;
        float halo = lens * 0.78;
        glow = (rim + halo) * env;
    } else if (mode < 1.5) {
        float maxR = length(size * 0.5) + 56.0;
        float openR = t * maxR;
        float d = dist - openR;
        float env = sin(PI * clamp(t * 1.04, 0.0, 1.0));
        float feather = 2.0 + 28.0 * env;
        inside = 1.0 - smoothstep(-feather, feather, d);
        float bandW = 14.0 + 36.0 * env;
        float lens = exp(-(d * d) / (2.0 * bandW * bandW)) * env;
        vec2 shift = dir * (lens * 0.022);
        vec2 disp = dir * (lens * 0.0055);
        float rCh = texture(source, clamp(uv - shift + disp, vec2(0.0), vec2(1.0))).r;
        float gCh = texture(source, clamp(uv - shift, vec2(0.0), vec2(1.0))).g;
        float bCh = texture(source, clamp(uv - shift - disp, vec2(0.0), vec2(1.0))).b;
        tex = vec4(rCh, gCh, bCh, tex.a);
        float rim = exp(-(d * d) / (2.0 * 3.2 * 3.2)) * 0.88;
        float halo = exp(-(d * d) / (2.0 * (bandW * 1.25) * (bandW * 1.25))) * 0.62;
        float sheen = exp(-(d * d) / (2.0 * 10.0 * 10.0)) * 0.35;
        glow = (rim + halo + sheen) * env;
    } else if (mode < 2.5) {
        inside = t;
    } else {
        float r = dist / max(length(size * 0.5), 1.0);
        float th = 1.16 - 1.20 * t;
        inside = smoothstep(th - 0.16, th + 0.04, r);
    }

    vec3 rgb = tex.rgb * inside + light * glow;
    float alpha = clamp(tex.a * inside + glow * 0.68, 0.0, 1.0);
    fragColor = vec4(rgb, alpha) * qt_Opacity;
}
