#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec2 origin;
    float t;
    vec4 cropA;
    vec4 cropB;
};
layout(binding = 1) uniform sampler2D before;
layout(binding = 2) uniform sampler2D after;

const float PI = 3.14159265;
const float BAND = 0.3;
const float EDGE = 0.1;

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 px = uv * size;

    float s = t * t * (3.0 - 2.0 * t);
    float env = max(0.0, sin(PI * t));
    float reedW = mix(14.0, 52.0, env) * max(1.0, size.y / 1080.0);

    float rel = (px.x - origin.x) / reedW;
    float cell = floor(rel + 0.5);
    float q = rel - cell;
    float centre = origin.x + cell * reedW;
    float reach = max(1.0, max(origin.x, size.x - origin.x) + reedW);
    float dist = abs(centre - origin.x) / reach;

    float front = mix(-BAND, 1.0 + BAND, s);
    float lag = 0.04 * (q + 0.5);
    float k = smoothstep(-EDGE, EDGE, front - dist - lag);

    float bend = q * 2.0;
    float lens = env * (0.55 + 0.45 * env);
    vec2 shift = vec2(-bend * reedW * 0.42 * lens, 0.0) / size;
    vec2 uvR = clamp(uv + shift, vec2(0.0), vec2(1.0));
    float lod = env * (1.6 + 1.4 * bend * bend);

    vec4 a = texture(before, cropA.xy + uv * cropA.zw);
    vec4 b = texture(after, cropB.xy + uv * cropB.zw);
    vec3 rgbA = a.rgb;
    vec3 rgbB = b.rgb;
    if (env > 0.002) {
        rgbA = texture(before, cropA.xy + uvR * cropA.zw, lod).rgb;
        rgbB = texture(after, cropB.xy + uvR * cropB.zw, lod).rgb;
    }
    vec3 c = mix(rgbA, rgbB, k);

    float edgePx = (0.5 - abs(q)) * reedW;
    float hair = exp(-(edgePx * edgePx) / 0.6);
    float sheenPx = (q + 0.22) * reedW;
    float sheen = exp(-(sheenPx * sheenPx) / (reedW * 0.9));
    float fall = 0.7 + 0.3 * (1.0 - uv.y);
    float shade = bend * bend * 0.06;
    c = c * (1.0 - env * shade) + vec3(env * fall * (hair * 0.14 + sheen * 0.05));

    fragColor = vec4(c, mix(a.a, b.a, k)) * qt_Opacity;
}
