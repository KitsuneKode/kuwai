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
    float reach;
    float inset;
    float style;
    float bright;
    float level;
    float wave;
    float phase;
    float sweep;
    float contrast;
    float light;
    vec4 room;
    vec4 hist0;
    vec4 hist1;
    vec4 tint;
    vec4 tint2;
    vec4 hole;
    vec4 hole2;
};

float sdBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float hist(float i) {
    return i < 0.5 ? hist0.x : i < 1.5 ? hist0.y : i < 2.5 ? hist0.z : i < 3.5 ? hist0.w
         : i < 4.5 ? hist1.x : i < 5.5 ? hist1.y : i < 6.5 ? hist1.z : hist1.w;
}

float along(float s) {
    float f = clamp(s, 0.0, 1.0) * 7.0;
    float i = floor(f);
    return mix(hist(i), hist(min(i + 1.0, 7.0)), smoothstep(0.0, 1.0, f - i));
}

float band(float x, float c, float w) {
    return 1.0 - smoothstep(w * 0.5 - 0.6, w * 0.5 + 0.6, abs(x - c));
}

void main() {
    vec2 p = origin + qt_TexCoord0 * size;
    vec2 hs = max(frame * 0.5, vec2(1.0));
    float r = min(radius, min(hs.x, hs.y));
    float d = sdBox(p, hs, r);

    vec2 q = abs(p) - hs;
    float k = smoothstep(-10.0, 10.0, q.x - q.y);
    float roomHere = mix(p.y < 0.0 ? room.y : room.w, p.x < 0.0 ? room.x : room.z, k);
    float inward = 1.0 - smoothstep(2.0, 5.0, roomHere);
    float outside = step(0.0, d);
    float side = mix(1.0 - inward, inward, 1.0 - outside);
    float reachHere = max(mix(min(reach, max(roomHere - 1.0, 0.0)), inset, 1.0 - outside), 1.0);
    float o = abs(d);
    if (side <= 0.001 || o > reachHere + 1.0) {
        fragColor = vec4(0.0);
        return;
    }
    float t = clamp(o / reachHere, 0.0, 1.0);
    float fade = pow(1.0 - t, 1.45) * (1.0 - smoothstep(0.76, 1.0, t));

    vec2 n = p / hs;
    float s = 1.0 - abs(atan(n.x, -n.y)) / 3.14159265;
    float run = s * (hs.x + hs.y);
    float lv = wave > 0.5 ? along(s) : 0.0;
    float tau = 6.2831853;
    float wv = sin(run / 11.0 - phase * tau) * 0.75 + sin(run / 23.0 + phase * tau + 1.3) * 0.25;
    float ds = (s - sweep) / 0.11;
    float lit = sweep > 0.0 && sweep < 1.0 ? exp(-ds * ds) : 0.0;
    float hot = clamp(bright + 0.6 * lit, 0.0, 1.0);
    float bloom = exp(-o / (6.0 + 7.0 * level)) * (0.3 + 0.3 * level + 0.3 * lit);

    float a = 0.0;
    float shade = 0.0;
    if (style < 0.5) {
        float env = mix(1.0, 0.65, smoothstep(0.15, 0.9, s));
        float c = min(3.5, 0.35 * reachHere);
        float amp = max(0.0, min(7.0, reachHere - c - 2.0));
        float at = c + amp * lv * wv;
        float w = mix(1.6, 2.6, contrast) + 0.6 * lv;
        float line = band(o, at, w);
        a = (line * mix(0.85, 1.0, contrast) + bloom * 0.8) * hot * env;
        shade = 0.12 + 0.35 * lv;
    } else if (style < 1.5) {
        float env = mix(1.0, 0.22, smoothstep(0.1, 0.85, s));
        float voice = max(lv, level * 0.5);
        float h1 = reachHere * env * (0.45 + 0.55 * voice) * (0.85 + 0.15 * wv * wave);
        float wv2 = sin(run / 11.0 - phase * tau + 2.1);
        float h2 = h1 * (0.55 + 0.12 * wv2 * wave);
        float body = (1.0 - smoothstep(h1 - 1.0, h1 + 1.0, o)) * max(1.0 - o / max(h1, 1.0), 0.0);
        float crest = band(o, h1, mix(1.4, 2.2, contrast)) * smoothstep(1.5, 4.0, h1);
        float echo = band(o, h2, 1.2) * smoothstep(2.0, 5.0, h2) * (0.3 + 0.5 * voice);
        a = (body * mix(0.62, 0.8, contrast) + crest * 0.9 + echo * 0.45 + lit * bloom) * hot * mix(0.35, 1.0, env);
        shade = clamp(o / max(h1, 1.0), 0.0, 1.0) * (0.25 + 0.4 * voice);
    } else {
        float env = mix(1.0, 0.78, smoothstep(0.12, 0.92, s));
        float halo = exp(-o / (5.5 + 10.0 * level)) * (0.4 + 0.42 * level + 0.32 * lit);
        float amp = max(0.0, min(6.5, reachHere - 4.0));
        float seen = smoothstep(0.02, 0.12, lv);
        float w1 = band(o, 2.4 + amp * lv * sin(run / 9.0 - phase * tau), 1.65) * seen;
        float w2 = band(o, 2.4 + amp * lv * 0.72 * sin(run / 14.0 + phase * tau + 1.7), 1.35) * seen;
        float w3 = band(o, 2.0 + amp * lv * 0.48 * sin(run / 19.0 - phase * tau * 1.4 + 3.1), 1.1) * seen;
        float rim = band(o, 0.9, mix(1.5, 2.4, contrast)) * mix(0.62, 0.96, contrast);
        a = (halo + rim + (w1 * 0.85 + w2 * 0.6 + w3 * 0.35) * (0.42 + 0.58 * lv)) * hot * env;
        float g = 0.5 + 0.5 * sin(s * tau * 1.5 + phase * tau);
        shade = clamp(g * (0.3 + 0.52 * level) + w2 * 0.45 + w3 * 0.25, 0.0, 1.0);
    }

    a = clamp(a * fade * mix(1.0, 0.85, inward * (1.0 - outside)), 0.0, 1.0);
    vec3 rgb = mix(tint.rgb, tint2.rgb, clamp(shade, 0.0, 1.0));
    float crestLift = (lit * 0.55 + level * 0.14 * (1.0 - t)) * mix(1.0, 0.45, light);
    rgb = mix(rgb, vec3(1.0), clamp(crestLift, 0.0, 0.68));
    vec2 inHole = step(hole.xy, p) * step(p, hole.xy + hole.zw);
    vec2 inHole2 = step(hole2.xy, p) * step(p, hole2.xy + hole2.zw);
    float alpha = a * side * (1.0 - max(inHole.x * inHole.y, inHole2.x * inHole2.y)) * qt_Opacity;
    fragColor = vec4(rgb * alpha, alpha);
}
