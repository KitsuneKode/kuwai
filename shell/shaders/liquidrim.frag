#version 440
// Liquid glass rim for the expanded island: the black body stays black;
// what reads as glass is the light at its edge. A hairline that brightens
// where the edge faces the light (the pointer, or above), a soft inner
// bevel that fades in a few pixels, and a faint sheen across the top third.
// No backdrop sampling (a layer surface can't see what's under it; the
// compositor's blur does that part). The outline is the one it lights:
// NotchShape's hanging from the edge (k = 1.28 r on its cubic's curve, ears
// on its flare), GlassCard's floating. Colours arrive premultiplied.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;      // px
    vec2 light;     // px, in the item
    float radius;
    float strength; // 0..1
    float full;     // 1: a floating card (all four corners); 0: hangs from the top edge
    float ear;      // px: the notch's concave ears (NotchShape), each side; 0 for none
    vec4 tint;      // the "needs you" light's colour (premultiplied)
    float glow;     // 0..1+: something waits on you — the rim lit in tint, inside and out
    float spread;   // px the item reaches past the shape (left, right, below) for the halo
    vec4 line;
};

const float NOTCH_K = 1.28;
const float NOTCH_N = 2.56;
const float CARD_K = 1.18;
const float CARD_N = 3.6;
const float EAR_N = 2.23;

float fall(float lo, float hi, float x) { return 1.0 - smoothstep(lo, hi, x); }

// The shape's own box: the item less the halo's room.
vec2 box() { return size - vec2(2.0 * spread, spread); }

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

// The whole outline: the body (bottom corners rounded, top running off the
// item) and, for a notch, the concave ears where it meets the screen edge:
float shape(vec2 px) {
    vec2 sz = box();
    float r = max(0.0, min(radius, min(sz.y * 0.5, sz.x * 0.5 - ear)));
    float e = min(ear, sz.y * 0.5);
    float card = step(0.5, full);
    float hx = sz.x * 0.5 - ear;
    float reach = card > 0.5 ? min(r * CARD_K, min(hx, sz.y * 0.5))
                             : min(r * NOTCH_K, min(hx, max(0.0, sz.y - e)));
    float lift = (1.0 - card) * (reach + 1.0);
    vec2 c = vec2(sz.x * 0.5, sz.y * 0.5 - lift * 0.5);
    vec2 b = vec2(hx, sz.y * 0.5 + lift * 0.5);
    float d = sdBox(px - c, b, reach, mix(NOTCH_N, CARD_N, card));
    if (ear > 0.5) {
        float strip = sdBox(px - vec2(sz.x * 0.5, 0.0), vec2(sz.x * 0.5, e), 0.0, NOTCH_N);
        float cut = min(sdFlare(px, vec2(0.0, e), e), sdFlare(px, vec2(sz.x, e), e));
        d = max(min(d, strip), -cut);
    }
    return d;
}

vec3 straight(vec4 c) { return c.a > 0.0001 ? c.rgb / c.a : vec3(0.0); }

void main() {
    vec2 px = qt_TexCoord0 * size - vec2(spread, 0.0);
    vec2 bs = box();
    float d = shape(px);                                // < 0 inside

    // Something waits on you: the edge lit in tint, bleeding a little inward
    // (light in the glass) and a soft halo outward, strongest below, gone
    // toward the screen edge (the notch hangs from it; nothing glows there).
    vec3 lit = vec3(0.0); float la = 0.0;
    if (glow > 0.001 && tint.a > 0.001) {
        float edge = fall(0.0, 1.8, abs(d + 0.9));
        float inner = exp(d / 9.0) * step(d, 0.0);
        float halo = exp(-max(d, 0.0) / max(spread * 0.42, 1.0)) * step(0.0, d);
        float down = smoothstep(0.0, bs.y * 0.7, px.y);
        float g = (edge * 0.62 + inner * 0.26 + halo * 0.42 * down) * glow;
        g *= mix(1.0, smoothstep(0.0, 2.5, px.y), step(0.5, ear));
        la = clamp(g * tint.a, 0.0, 1.0);
        lit = straight(tint) * la;
    }
    float halfPixel = max(0.5 * fwidth(d), 0.0001);
    if (d > halfPixel) { fragColor = vec4(lit, la) * qt_Opacity; return; }

    // Edge normal from the SDF's gradient.
    vec2 e = vec2(0.75, 0.0);
    vec2 n = normalize(vec2(shape(px + e.xy) - shape(px - e.xy),
                            shape(px + e.yx) - shape(px - e.yx)) + 1e-5);
    vec2 toL = normalize(light - px + 1e-5);
    float facing = clamp(dot(n, toL) * 0.5 + 0.5, 0.0, 1.0);
    float near = exp(-length(light - px) / max(bs.x, 1.0) * 2.2);

    float hair = fall(0.0, 1.6, abs(d + 0.8));
    float bevel = exp(d / 7.0) * step(d, 0.0);                  // inner, fades in ~7 px
    float sheen = fall(0.0, bs.y * 0.35, px.y) * 0.035;

    // An even hairline all round (it follows the corners, not just the flat
    // bottom), brighter where it faces the light.
    float a = hair * (0.26 + 0.38 * facing * (0.45 + 0.55 * near))
            + bevel * 0.06 * facing
            + sheen;
    a *= strength * fall(-halfPixel, halfPixel, d);
    a *= mix(1.0, smoothstep(0.0, 2.5, px.y), step(0.5, ear));   // the ears' line dissolves into the edge
    a = clamp(a, 0.0, 1.0);
    vec4 lineInk = line * a;
    float oa = clamp(lineInk.a + la * (1.0 - lineInk.a), 0.0, 1.0);
    fragColor = vec4(lineInk.rgb + lit * (1.0 - lineInk.a), oa) * qt_Opacity;   // premultiplied
}
