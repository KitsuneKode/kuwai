#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec2 wallSize;
    float time;
};
layout(binding = 1) uniform sampler2D wall;

const vec3 ROSE = vec3(0.925, 0.498, 0.592);
const float HORIZON = 0.62;

float hash1(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec2 cover(vec2 uv) {
    float sa = size.x / max(size.y, 1.0);
    float wa = wallSize.x / max(wallSize.y, 1.0);
    vec2 s = sa > wa ? vec2(1.0, wa / sa) : vec2(sa / wa, 1.0);
    return clamp((uv - 0.5) * s + 0.5, 0.0, 1.0);
}

vec3 still(vec2 uv) { return texture(wall, cover(uv)).rgb; }

float stars(vec2 uv, float t) {
    vec2 g = uv * vec2(size.x / max(size.y, 1.0), 1.0) * 90.0;
    vec2 id = floor(g);
    float n = hash1(id);
    if (n < 0.985) return 0.0;
    vec2 p = vec2(fract(n * 31.7), fract(n * 57.3)) * 0.6 + 0.2;
    float d = length(fract(g) - p);
    float tw = 0.6 + 0.4 * sin(t * (0.4 + fract(n * 91.1)) + n * 40.0);
    return (1.0 - smoothstep(0.0, 0.12, d)) * tw;
}

float swell(float x, float z, float t) {
    return sin(x * 9.0 * z + t * 0.55 + z * 1.4) * 0.5
         + sin(x * 17.0 * z - t * 0.37 + z * 2.3) * 0.3
         + sin(z * 4.0 - t * 0.7) * 0.6;
}

void main() {
    vec2 uv = qt_TexCoord0;
    float t = time;
    float above = 1.0 - smoothstep(HORIZON - 0.002, HORIZON + 0.002, uv.y);
    vec3 sky = still(uv) * 0.42;
    float lum = dot(sky, vec3(0.2126, 0.7152, 0.0722));
    sky += vec3(stars(uv, t)) * 0.55 * (1.0 - smoothstep(0.08, 0.30, lum)) * smoothstep(0.0, HORIZON * 0.6, HORIZON - uv.y);
    float band = exp(-abs(uv.y - HORIZON) * 34.0);
    sky += ROSE * (band * 0.30 + exp(-(HORIZON - uv.y) * 6.0) * 0.06);
    float d = clamp((uv.y - HORIZON) / (1.0 - HORIZON), 0.0, 1.0);
    float z = 1.0 / (d + 0.06);
    float w = swell(uv.x, z * 0.12, t);
    float wx = swell(uv.x + 0.13, z * 0.1, t * 1.1);
    vec2 ref = vec2(uv.x + wx * 0.006 * d, HORIZON - (uv.y - HORIZON) * 0.9 + w * 0.012 * (0.2 + d));
    ref.y = clamp(ref.y, 0.0, HORIZON - 0.003);
    vec3 water = still(ref) * (0.20 + 0.06 * d);
    float glint = exp(-d * 5.0) * (0.5 + 0.5 * sin(uv.x * 140.0 * (1.0 - d * 0.7) + w * 3.0 + t * 0.4));
    water += ROSE * (exp(-d * 9.0) * 0.22 + glint * 0.10 * (1.0 - d));
    water *= 0.92 + 0.08 * w * (1.0 - d * 0.5);
    water = mix(water, vec3(0.02, 0.025, 0.04), d * 0.35);
    vec3 c = mix(water, sky, above);
    fragColor = vec4(max(c, vec3(0.0)), 1.0) * qt_Opacity;
}
