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

const float TAU = 6.2831853;
const vec3 AMBER = vec3(0.937, 0.490, 0.290);

float hash1(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec2 cover(vec2 uv) {
    float sa = size.x / max(size.y, 1.0);
    float wa = wallSize.x / max(wallSize.y, 1.0);
    vec2 s = sa > wa ? vec2(1.0, wa / sa) : vec2(sa / wa, 1.0);
    return clamp((uv - 0.5) * s + 0.5, 0.0, 1.0);
}

vec3 still(vec2 uv) { return texture(wall, cover(uv)).rgb; }

vec3 fogged(vec2 uv) {
    vec2 o = 2.5 / max(size, vec2(1.0));
    vec3 c = still(uv) * 0.4;
    c += still(uv + vec2(o.x, o.y)) * 0.15;
    c += still(uv + vec2(-o.x, o.y)) * 0.15;
    c += still(uv + vec2(o.x, -o.y)) * 0.15;
    c += still(uv + vec2(-o.x, -o.y)) * 0.15;
    return c;
}

vec3 slide(vec2 uv, float scale, float t) {
    vec2 aspect = vec2(1.0, 2.6);
    vec2 g = uv * vec2(size.x / max(size.y, 1.0), 1.0) * scale;
    g.y -= t * 0.06;
    vec2 cell = g * vec2(1.0, 1.0 / aspect.y);
    vec2 id = floor(cell);
    vec2 st = fract(cell) - 0.5;
    float n = hash1(id);
    float r = 0.11 + 0.05 * fract(n * 7.31);
    if (abs(st.x - (n - 0.5) * 0.7) >= r) return vec3(0.0);
    float tt = t * (0.35 + 0.25 * n) + n * TAU;
    float y = -0.42 * sin(tt + sin(tt + 0.5 * sin(tt)));
    vec2 p = vec2((n - 0.5) * 0.7, -y);
    vec2 d = (st - p) * aspect;
    float len = length(d);
    float body = 1.0 - smoothstep(r * 0.55, r, len);
    float above = st.y - p.y;
    float trailTop = smoothstep(-0.02, 0.0, -above) * (1.0 - smoothstep(0.0, 0.45, -above));
    vec2 tst = vec2(st.x, fract(st.y * 7.0) - 0.5);
    float tr = 1.0 - smoothstep(r * 0.15, r * 0.4, length((tst - vec2(p.x, 0.0)) * vec2(1.0, 0.35)));
    float trail = tr * trailTop * 0.8;
    vec2 normal = d / max(r, 0.001);
    return vec3(normal * body, max(body, trail));
}

vec3 dots(vec2 uv, float scale, float t) {
    vec2 g = uv * vec2(size.x / max(size.y, 1.0), 1.0) * scale;
    vec2 id = floor(g);
    vec2 st = fract(g) - 0.5;
    float n = hash1(id + 3.7);
    if (fract(n * 3.17) < 0.6) return vec3(0.0);
    vec2 p = (vec2(n, fract(n * 13.7)) - 0.5) * 0.7;
    float life = fract(t * 0.05 + n);
    float fade = smoothstep(0.0, 0.2, life) * (1.0 - smoothstep(0.6, 1.0, life));
    float r = 0.12 * fade;
    vec2 d = st - p;
    float m = (1.0 - smoothstep(r * 0.6, r + 0.001, length(d))) * step(0.15, fade);
    return vec3(d / max(r, 0.001) * m, m);
}

float bokeh(vec2 px, vec2 c, float r) {
    float d = length(px - c);
    return (1.0 - smoothstep(r * 0.82, r, d)) * (0.75 + 0.25 * smoothstep(r * 0.5, r * 0.95, d));
}

void main() {
    vec2 uv = qt_TexCoord0;
    float t = time;
    vec3 a = slide(uv, 5.0, t);
    vec3 b = slide(uv + vec2(0.37, 0.11), 8.0, t * 1.13);
    vec3 s = dots(uv, 18.0, t);
    vec2 n = a.xy * a.z + b.xy * b.z * 0.7 + s.xy * s.z * 0.5;
    float wet = clamp(a.z + b.z + s.z, 0.0, 1.0);
    vec3 c = wet < 1.0 ? fogged(uv) * 0.9 : vec3(0.0);
    if (wet > 0.0) {
        c = mix(c, still(uv - n * 0.045) * 0.96, wet);
        float rim = clamp(length(n), 0.0, 1.0);
        float lit = clamp(dot(n, vec2(-0.45, -0.75)), 0.0, 1.0);
        c += vec3(0.06) * smoothstep(0.35, 0.9, lit) * (a.z + b.z * 0.7);
        c *= 1.0 - 0.25 * smoothstep(0.7, 1.0, rim) * wet;
    }
    float aspect = size.x / max(size.y, 1.0);
    vec2 px = vec2(uv.x * aspect, uv.y);
    float drift = TAU * 0.05 * t;
    float glow = 0.0;
    for (int i = 0; i < 3; i++) {
        float k = float(i);
        vec2 base = vec2((0.22 + 0.29 * k) * aspect, 0.30 + 0.22 * fract(k * 0.618 + 0.3));
        float reach = 0.075 + 0.02 * k;
        if (abs(px.x - base.x) >= reach + 0.05 || abs(px.y - base.y) >= reach + 0.035) continue;
        vec2 c0 = base + vec2(0.05 * sin(drift + k * 2.1), 0.035 * cos(drift * 0.8 + k * 1.7));
        glow += bokeh(px, c0, reach) * (0.11 - 0.02 * k);
    }
    c = c + AMBER * glow * (1.0 - wet * 0.5);
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
