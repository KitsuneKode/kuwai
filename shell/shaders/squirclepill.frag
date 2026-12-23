#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float radius;
    float spread;
    vec4 fill;
    vec4 tone;
    float aura;
    float edgeBoost;
    float foot;
    float ring;
};

float fall(float lo, float hi, float x) { return 1.0 - smoothstep(lo, hi, x); }

float sdSquircle(vec2 p, vec2 b, float r) {
    float rr = min(r * 1.18, min(b.x, b.y));
    if (rr <= 0.5) {
        vec2 q = abs(p) - b;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
    }
    vec2 q = abs(p) - (b - vec2(rr));
    vec2 u = max(q, 0.0) / rr;
    float l = pow(pow(u.x, 3.6) + pow(u.y, 3.6), 1.0 / 3.6);
    return (l - 1.0) * rr + min(max(q.x, q.y), 0.0);
}

vec4 over(vec4 src, vec4 dst) {
    return src + dst * (1.0 - src.a);
}

vec3 straight(vec4 c) { return c.a > 0.0001 ? c.rgb / c.a : vec3(0.0); }

void main() {
    vec2 s = max(size, vec2(2.0));
    vec2 bs = max(s - vec2(2.0 * spread), vec2(2.0));
    vec2 px = qt_TexCoord0 * s - vec2(spread);
    vec2 hs = bs * 0.5;
    float r = clamp(radius, 0.0, min(hs.x, hs.y));
    float d = sdSquircle(px - hs, hs, r);
    vec3 fillRgb = straight(fill);
    vec3 toneRgb = straight(tone);

    vec4 outCol = vec4(0.0);
    if (aura > 0.001 && tone.a > 0.001) {
        float halo = exp(-max(d, 0.0) / max(spread * 0.36, 0.9)) * step(0.0, d);
        float ha = clamp(halo * 0.26 * aura * tone.a, 0.0, 0.42);
        outCol = vec4(toneRgb * ha, ha);
    }

    float halfPixel = max(0.5 * fwidth(d), 0.0001);
    float aa = fall(-halfPixel, halfPixel, d);
    if (aa <= 0.0001) {
        fragColor = outCol * qt_Opacity;
        return;
    }

    float yFrac = clamp(px.y / bs.y, 0.0, 1.0);
    vec3 topLift = mix(fillRgb, vec3(1.0), 0.045);
    vec3 botShade = fillRgb * foot;
    vec3 bodyRgb = mix(topLift, botShade, smoothstep(0.0, 1.0, yFrac));
    vec4 body = vec4(bodyRgb * fill.a, fill.a);

    float topSheen = fall(0.0, 0.28, yFrac) * 0.028;
    body = over(vec4(vec3(topSheen), topSheen), body);

    vec2 e = vec2(0.75, 0.0);
    vec2 n = normalize(vec2(
        sdSquircle(px + e.xy - hs, hs, r) - sdSquircle(px - e.xy - hs, hs, r),
        sdSquircle(px + e.yx - hs, hs, r) - sdSquircle(px - e.yx - hs, hs, r)
    ) + 1e-5);
    float topFace = clamp(dot(n, vec2(0.0, -1.0)) * 0.5 + 0.5, 0.0, 1.0);
    float rimBand = fall(0.1, 0.95, abs(d + 0.65)) * fall(-0.55, 0.15, d);

    float specA = clamp((0.08 + 0.20 * pow(topFace, 1.6) + 0.28 * edgeBoost) * rimBand, 0.0, 0.62);
    body = over(vec4(vec3(specA), specA), body);

    if (tone.a > 0.001) {
        float innerGlow = exp(d / 2.2) * step(d, 0.0) * (0.05 + 0.05 * aura);
        float toneRim = fall(0.05, 0.95, abs(d + 0.60)) * (0.50 + 0.42 * aura);
        float ta = clamp((innerGlow + toneRim) * tone.a, 0.0, 0.92);
        body = over(vec4(toneRgb * ta, ta), body);
    }

    float darkOuter = smoothstep(-0.65, -0.05, d) * ring;
    body = mix(body, vec4(0.0, 0.0, 0.0, fill.a), darkOuter);

    vec4 merged = over(body * aa, outCol);
    fragColor = merged * qt_Opacity;
}
