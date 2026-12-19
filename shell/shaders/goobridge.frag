#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec4 notchRect;
    float radius;
    float ear;
    float full;
    vec4 blobRect;
    float blobRadius;
    float bridge;
    float reach;
    float blobOwn;
    vec4 fill;
    vec4 edge;
};

const float NOTCH_K = 1.28;
const float NOTCH_N = 2.56;
const float CARD_K = 1.18;
const float CARD_N = 3.6;
const float EAR_N = 2.23;

float fall(float lo, float hi, float x) { return 1.0 - smoothstep(lo, hi, x); }

float sdBox(vec2 p, vec2 b, float rr, float cn) {
    if (rr <= 0.5) {
        vec2 q = abs(p) - b;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
    }
    vec2 q = abs(p) - (b - vec2(rr));
    vec2 u = max(q, 0.0) / rr;
    float l = pow(pow(u.x, cn) + pow(u.y, cn), 1.0 / cn);
    return (l - 1.0) * rr + min(max(q.x, q.y), 0.0);
}

float sdFlare(vec2 p, vec2 c, float r) {
    vec2 u = abs(p - c) / r;
    return (pow(pow(u.x, EAR_N) + pow(u.y, EAR_N), 1.0 / EAR_N) - 1.0) * r;
}

float sdNotch(vec2 px) {
    vec2 sz = max(notchRect.zw, vec2(2.0));
    vec2 p = px - notchRect.xy;
    float r = max(0.0, min(radius, min(sz.y * 0.5, sz.x * 0.5 - ear)));
    float e = min(ear, sz.y * 0.5);
    float card = step(0.5, full);
    float hx = sz.x * 0.5 - ear;
    float reachK = card > 0.5 ? min(r * CARD_K, min(hx, sz.y * 0.5))
                              : min(r * NOTCH_K, min(hx, max(0.0, sz.y - e)));
    float lift = (1.0 - card) * (reachK + 1.0);
    vec2 c = vec2(sz.x * 0.5, sz.y * 0.5 - lift * 0.5);
    vec2 b = vec2(hx, sz.y * 0.5 + lift * 0.5);
    float d = sdBox(p - c, b, reachK, mix(NOTCH_N, CARD_N, card));
    if (ear > 0.5) {
        float strip = sdBox(p - vec2(sz.x * 0.5, 0.0), vec2(sz.x * 0.5, e), 0.0, NOTCH_N);
        float cut = min(sdFlare(p, vec2(0.0, e), e), sdFlare(p, vec2(sz.x, e), e));
        d = max(min(d, strip), -cut);
    }
    return d;
}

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

float sdBlob(vec2 px) {
    vec2 hs = max(blobRect.zw * 0.5, vec2(0.5));
    float r = clamp(blobRadius, 0.0, min(hs.x, hs.y));
    return sdSquircle(px - blobRect.xy - hs, hs, r);
}

float smin(float a, float b, float k) {
    if (k <= 0.0001) return min(a, b);
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

void main() {
    vec2 px = qt_TexCoord0 * size;
    float dn = sdNotch(px);
    float db = sdBlob(px);
    float k = clamp(bridge, 0.0, 1.0) * reach;
    float dm = smin(dn, db, k);
    float own = step(0.5, blobOwn);
    vec3 halfPixel = max(0.5 * fwidth(vec3(dn, db, dm)), vec3(0.0001));
    float outside = smoothstep(-halfPixel.x, halfPixel.x, dn) * mix(smoothstep(-halfPixel.y, halfPixel.y, db), 1.0, own);
    float body = fall(-halfPixel.z, halfPixel.z, dm) * outside;
    float hair = fall(0.0, 1.0, abs(dm + 0.5)) * smoothstep(0.0, 1.5, dn) * mix(smoothstep(0.0, 1.5, db), 1.0, own);
    vec4 base = fill * body;
    float ha = clamp(hair * edge.a, 0.0, 1.0);
    vec4 lit = edge * (ha / max(edge.a, 0.0001));
    fragColor = (lit + base * (1.0 - ha)) * qt_Opacity;
}
