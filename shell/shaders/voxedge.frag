#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec2 origin;
    vec2 frame;
    float radius;
    float bend;
    float border;
    float veil;
    float spill;
    float start;
    float tap;
    float style;
    float bright;
    float level;
    float crest;
    float wave;
    float phase;
    float orbit;
    float glide;
    float sweep;
    float contrast;
    float light;
    vec4 hist0;
    vec4 hist1;
    vec4 hole;
    vec4 hole2;
    vec4 tint;
    vec4 tint2;
    vec4 tint3;
};

const float TAU = 6.2831853;
const float QUARTER_TURN = 1.5707963;

float sdBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float arcAt(vec2 p, vec2 hs, float rv) {
    vec2 m = abs(p);
    vec2 c = hs - vec2(rv);
    float run = m.x <= c.x ? m.x
              : m.y <= c.y ? c.x + QUARTER_TURN * rv + (c.y - m.y)
              : c.x + rv * atan(m.x - c.x, max(m.y - c.y, 0.0001));
    float q = c.x + QUARTER_TURN * rv + c.y;
    if (p.y < 0.0) return p.x >= 0.0 ? run : 4.0 * q - run;
    return p.x >= 0.0 ? 2.0 * q - run : 2.0 * q + run;
}

float hist(float i) {
    return i < 0.5 ? hist0.x : i < 1.5 ? hist0.y : i < 2.5 ? hist0.z : i < 3.5 ? hist0.w
         : i < 4.5 ? hist1.x : i < 5.5 ? hist1.y : i < 6.5 ? hist1.z : hist1.w;
}

float along(float x) {
    float f = clamp(x, 0.0, 7.0);
    float i = floor(f);
    return mix(hist(i), hist(min(i + 1.0, 7.0)), smoothstep(0.0, 1.0, f - i));
}

float band(float x, float c, float w) {
    return 1.0 - smoothstep(w * 0.5 - 0.6, w * 0.5 + 0.6, abs(x - c));
}

float cycles(float per, float wavelength) {
    return max(1.0, floor(per / wavelength + 0.5));
}

vec3 flow3(float g) {
    float a = fract(g) * 3.0;
    vec3 peak = mix(tint.rgb, tint3.rgb, 0.45);
    if (a < 1.0) return mix(tint.rgb, tint2.rgb, smoothstep(0.0, 1.0, a));
    if (a < 2.0) return mix(tint2.rgb, peak, smoothstep(0.0, 1.0, a - 1.0));
    return mix(peak, tint.rgb, smoothstep(0.0, 1.0, a - 2.0));
}

void main() {
    vec2 p = origin + qt_TexCoord0 * size;
    vec2 hs = max(frame * 0.5, vec2(1.0));
    float r = min(radius, min(hs.x, hs.y));
    float d = sdBox(p, hs, r);
    float inner = max(-d, 0.0);
    float outer = max(d, 0.0);
    if (d > spill + 1.5 || inner > veil) {
        fragColor = vec4(0.0);
        return;
    }

    float rv = clamp(bend, 0.0, min(hs.x, hs.y));
    float per = 4.0 * (hs.x + hs.y - 2.0 * rv + QUARTER_TURN * rv);
    float u = arcAt(p, hs, rv);
    float t = u / per;
    float da = abs(u - start);
    da = min(da, per - da);

    float e = clamp(level, 0.0, 1.0);
    float cr = clamp(crest, 0.0, 1.0);
    float x = da / max(tap, 1.0) - glide;
    float nearby = mix(along(x), e * 0.7, smoothstep(5.0, 7.0, x));
    float voice = wave > 0.5 ? max(nearby, e * 0.4) : e * 0.7;

    float lit = 0.0;
    if (sweep > 0.0 && sweep < 1.0) {
        float ds = (da - sweep * per * 0.5) / 140.0;
        lit = exp(-ds * ds);
    }

    float bw = max(border, 1.5) + 0.8 * contrast;
    float rim = band(d, -bw * 0.5, bw);
    float fadeIn = 1.0 - smoothstep(veil * 0.55, veil, inner);
    float spillFade = spill > 0.5 ? 1.0 - smoothstep(spill * 0.5, spill + 1.0, outer) : 0.0;
    float g = t * cycles(per, 1100.0) - orbit;
    vec3 hue = flow3(g);

    vec3 col = vec3(0.0);
    float a = 0.0;

    if (style > 1.5) {
        float energy = clamp(0.55 * voice + 0.45 * e + 0.5 * cr, 0.0, 1.0);
        float und = 0.6 * sin(TAU * (t * cycles(per, 560.0) - phase))
                  + 0.4 * sin(TAU * (t * cycles(per, 340.0) + 2.0 * phase) + 1.3);
        float swell = 1.0 + 0.32 * und * (0.3 + 0.7 * energy) * wave;
        float k1 = 2.4 + 1.6 * energy;
        float k2 = (6.0 + 9.0 * energy + 4.0 * cr) * swell;
        float inside = step(d, 0.0);
        float bloom = (0.5 * exp(-inner / k1) + 0.5 * exp(-inner / k2)) * fadeIn * inside;
        float mist = exp(-outer / (4.0 + 6.0 * energy)) * spillFade * step(0.0, d);
        float veilA = bloom * (0.4 + 0.5 * energy + 0.45 * lit) * mix(1.0, 0.55, light) * mix(1.0, 0.45, contrast);
        float rimA = rim * mix(0.85, 1.0, contrast);
        float mistA = mist * (0.32 + 0.42 * energy) * mix(1.0, 0.6, light);
        float depth = clamp(inner / max(k2 * 2.0, 1.0), 0.0, 1.0);
        vec3 deep = flow3(g + 0.33 + 0.12 * und);
        vec3 body = mix(hue, deep, depth);
        body = clamp(mix(vec3(dot(body, vec3(0.2126, 0.7152, 0.0722))), body, 1.3), 0.0, 1.0);
        float glint = clamp(0.4 * rim + 0.3 * cr * exp(-inner / 2.5) + 0.75 * lit * exp(-inner / 8.0), 0.0, 1.0);
        float rimMix = rimA / max(rimA + veilA + mistA, 0.0001);
        vec3 shade = mix(mix(body, hue, rimMix), tint3.rgb, glint * mix(0.8, 0.5, light));
        a = rimA + veilA + mistA;
        col = shade * a;
    } else if (style < 0.5) {
        float w1 = sin(TAU * (t * cycles(per, 300.0) - phase));
        float w2 = sin(TAU * (t * cycles(per, 190.0) - 2.0 * phase) + 1.7);
        float w3 = sin(TAU * (t * cycles(per, 120.0) + phase) + 0.6);
        float bond = 0.55 * w1 + 0.3 * w2 + 0.15 * w3;
        float amp = 1.0 + (8.0 * voice + 3.0 * cr) * wave;
        float base = bw + 2.0;
        float y1 = base + amp * (0.5 + 0.5 * (0.75 * bond + 0.25 * w1));
        float y2 = base + 1.0 + amp * 0.82 * (0.5 + 0.5 * (0.75 * bond + 0.25 * w2));
        float y3 = base + 2.0 + amp * 0.64 * (0.5 + 0.5 * (0.75 * bond + 0.25 * w3));
        float inside = step(d, 0.0);
        float s1 = band(inner, y1, 1.5 + 0.5 * contrast) * inside;
        float s2 = band(inner, y2, 1.1) * inside;
        float s3 = band(inner, y3, 0.9) * inside;
        float sheen = exp(-abs(inner - y1) / (2.5 + 3.0 * voice)) * (0.18 + 0.26 * voice + 0.2 * cr) * inside;
        float silk = (1.0 - smoothstep(y1 - 0.8, y1 + 0.8, inner)) * (0.1 + 0.18 * voice) * inside;
        float hair = rim * 0.5;
        float mist = exp(-outer / 3.0) * spillFade * step(0.0, d) * (0.18 + 0.25 * voice);
        float k = mix(1.0, 0.7, light);
        float a1 = (s1 * 0.95 + sheen * k + silk * k) * fadeIn;
        float a2 = s2 * (0.4 + 0.35 * voice) * fadeIn;
        float a3 = s3 * (0.25 + 0.4 * voice + 0.3 * cr) * fadeIn;
        float ah = hair + mist + 0.6 * lit * (s1 + hair);
        col = mix(hue, tint3.rgb, 0.6 * lit) * (a1 + ah) + tint2.rgb * a2 + tint3.rgb * a3;
        a = a1 + a2 + a3 + ah;
    } else {
        float hair = band(d, -max(border, 1.0) * 0.5, max(border, 1.0) + 0.6 * contrast) * mix(0.88, 1.0, contrast);
        float breath = exp(-inner / (5.0 + 7.0 * e)) * (0.14 + 0.26 * e + 0.2 * lit) * (1.0 - smoothstep(veil * 0.4, veil * 0.8, inner))
                     * step(d, 0.0) * mix(1.0, 0.7, light) * mix(1.0, 0.4, contrast);
        float mist = exp(-outer / 2.5) * spillFade * step(0.0, d) * (0.14 + 0.2 * e);
        vec3 calm = mix(tint.rgb, tint2.rgb, 0.3 + 0.3 * sin(TAU * g));
        a = hair + breath + mist;
        col = mix(calm, tint3.rgb, 0.5 * lit + 0.15 * hair) * a;
    }

    vec3 rgb = col / max(a, 0.0001);
    a = clamp(a * bright, 0.0, 1.0);
    vec2 inHole = step(hole.xy, p) * step(p, hole.xy + hole.zw);
    vec2 inHole2 = step(hole2.xy, p) * step(p, hole2.xy + hole2.zw);
    float alpha = a * (1.0 - max(inHole.x * inHole.y, inHole2.x * inHole2.y)) * qt_Opacity;
    fragColor = vec4(clamp(rgb, 0.0, 1.0) * alpha, alpha);
}
