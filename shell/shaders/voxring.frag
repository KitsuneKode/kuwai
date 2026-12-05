#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float pad;
    float radius;
    float band;
    float stroke;
    float inward;
    float alpha;
    float glowMax;
    float level;
    float wave;
    float ribbon;
    float spectrum;
    float aurora;
    float drift;
    float pulse;
    float sweep;
    vec4 hole;
    vec4 hole2;
    vec4 hist0;
    vec4 hist1;
    vec4 ribbonAt;
    vec4 tint;
    vec4 tint2;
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

void main() {
    vec2 px = qt_TexCoord0 * size;
    vec2 hs = size * 0.5;
    vec2 p = px - hs;
    vec2 box = max(hs - vec2(pad), vec2(1.0));
    float d = sdBox(p, box, min(radius, min(box.x, box.y)));
    if (d > pad || d < -band - pad) {
        fragColor = vec4(0.0);
        return;
    }
    float mid = -band * 0.5;
    float side = inward > 0.5 ? mid - d : d - mid;
    float half_ = stroke * 0.5;
    float line = smoothstep(half_ + 0.6, half_ - 0.6, abs(d - mid));

    float out_ = max(side - half_, 0.0);
    float halo = side > 0.0 ? exp(-out_ / (3.0 + 8.0 * level)) * glowMax * level : 0.0;

    vec2 q = p / box;
    float s = 1.0 - abs(atan(q.x, -q.y)) / 3.14159265;
    float lv = along(s) * wave;
    float run = s * (box.x + box.y);
    float at = half_ + 2.5 + lv * 2.5 * sin(run / mix(4.0, 6.0, aurora));
    float wl = (1.0 - smoothstep(0.25, 1.0, abs(side - at))) * smoothstep(0.02, 0.12, lv) * (0.35 + 0.65 * lv);

    float edgeY = ribbonAt.y > 0.5 ? -1.0 : 1.0;
    float u = (p.x - ribbonAt.x) / box.x;
    float onEdge = step(0.0, p.y * edgeY) * step(abs(p.y), box.y + pad) * step(box.y - radius * 0.5, abs(p.y));
    float spread = clamp(abs(u) / 0.5, 0.0, 1.0);
    float rh = along(1.0 - spread) * (1.0 - smoothstep(0.6, 1.0, spread)) * 10.0 * ribbon;
    float rFill = side > half_ && rh > 0.3 ? smoothstep(rh + 0.8, rh - 0.8, out_) * onEdge : 0.0;
    float rMix = rh > 0.0 ? clamp(out_ / max(rh, 1.0), 0.0, 1.0) : 0.0;

    float g = 0.5 + 0.5 * sin(s * 6.2831853 + drift * 6.2831853);
    float shade = spectrum * g * (0.45 + 0.55 * level);

    float lit = sweep > 0.0 && sweep < 1.0 ? exp(-pow((s - sweep) / 0.06, 2.0)) * (1.0 - sweep * 0.6) : 0.0;
    float sheen = side > 0.0 ? exp(-out_ / 5.0) * 0.35 * lit : 0.0;

    float body = alpha * mix(1.0, 0.55 + 0.45 * level, pulse);
    float rib = rFill * alpha * (0.75 + 0.25 * rMix) * glowMax / 0.45;
    float a = clamp(line * (body + lit * 0.5) + halo * (1.0 - 0.5 * wave) * (1.0 - 0.6 * ribbon) + wl * alpha * glowMax / 0.45 + sheen + rib, 0.0, 1.0);
    vec3 rgb = mix(tint.rgb, tint2.rgb, clamp(max(shade, rFill * rMix), 0.0, 1.0));
    vec4 plain = vec4(rgb * a, a);

    float aStroke = line * (body + lit * 0.5) + sheen;
    float aHalo = halo * 0.8;
    float aWave = wl * alpha * glowMax / 0.45;
    float sum = aStroke + aHalo + aWave;
    vec3 pm = mix(tint.rgb, tint2.rgb, 0.2 * level) * aStroke
            + mix(tint.rgb, tint2.rgb, 0.45 * level) * aHalo
            + mix(tint.rgb, tint2.rgb, 0.3 + 0.5 * lv) * aWave;
    float aa = clamp(sum, 0.0, 1.0);
    vec4 glow = vec4(pm * (aa / max(sum, 0.0001)), aa);

    vec2 inHole = step(hole.xy, px) * step(px, hole.xy + hole.zw);
    vec2 inHole2 = step(hole2.xy, px) * step(px, hole2.xy + hole2.zw);
    float cut = max(inHole.x * inHole.y, inHole2.x * inHole2.y);
    fragColor = mix(plain, glow, aurora) * (1.0 - cut) * qt_Opacity;
}
