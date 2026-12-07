#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec2 pill;
    vec2 opening;
    vec4 clockBox;
    vec4 pillBox;
    vec4 keyAge;
    vec4 cropSharp;
    vec4 cropSoft;
    float frost;
    float clear;
    float mode;
    float motion;
    float seed;
};
layout(binding = 1) uniform sampler2D sharp;
layout(binding = 2) uniform sampler2D soft;

const float PI = 3.14159265;

float grain(vec2 p) {
    vec2 q = fract(p * vec2(0.1373, 0.2719));
    q += dot(q, q.yx + 23.17);
    return fract((q.x + q.y) * q.x);
}

float lump(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 w = f * f * (3.0 - 2.0 * f);
    float a = grain(i);
    float b = grain(i + vec2(1.0, 0.0));
    float c = grain(i + vec2(0.0, 1.0));
    float d = grain(i + vec2(1.0, 1.0));
    return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}

float breathField(vec2 p) {
    float v = lump(p) * 0.55;
    v += lump(p * 2.03 + 7.1) * 0.3;
    v += lump(p * 4.11 + 13.7) * 0.15;
    return v;
}

float zone(vec2 px, vec4 box, float pad) {
    vec2 reach = box.zw * 0.5 + vec2(pad);
    vec2 d = (px - (box.xy + box.zw * 0.5)) / max(reach, vec2(1.0));
    return 1.0 - smoothstep(0.75, 1.45, length(d));
}

vec3 frosted(sampler2D tex, vec4 crop, vec2 uv, float lod) {
    vec2 uvc = crop.xy + uv * crop.zw;
    vec2 r = exp2(lod) * 1.6 / size * crop.zw;
    vec3 c = texture(tex, uvc, lod).rgb * 0.36;
    c += texture(tex, uvc + vec2(r.x, 0.0), lod).rgb * 0.16;
    c += texture(tex, uvc - vec2(r.x, 0.0), lod).rgb * 0.16;
    c += texture(tex, uvc + vec2(0.0, r.y), lod).rgb * 0.16;
    c += texture(tex, uvc - vec2(0.0, r.y), lod).rgb * 0.16;
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = mix(vec3(l), c, 1.18);
    return mix(c, vec3(0.92), 0.05);
}

float ripple(float age, float dist, float reach) {
    if (age >= 1.0) return 0.0;
    float r = age * reach;
    float w = 26.0 + 90.0 * age;
    float x = (dist - r) / w;
    float fade = (1.0 - age) * (1.0 - age);
    return exp(-x * x) * fade;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 px = uv * size;
    float diag = length(size);
    vec2 field = px / max(size.y, 1.0) * 3.2 + vec2(seed);
    float uneven = breathField(field);

    vec2 fromOpen = px - opening;
    float openDist = length(fromOpen);
    float openFar = length(max(opening, size - opening)) + 160.0;
    float edgeJitter = (uneven - 0.5) * 140.0;
    float front = mix(-160.0, openFar, clear) + edgeJitter * sin(PI * clear);

    if (mode > 0.5) {
        float zoom = 1.0 + 0.06 * (1.0 - clear) * motion;
        vec2 uvz = (uv - 0.5) / zoom + 0.5;
        if (motion < 0.5) {
            vec4 s = texture(sharp, cropSharp.xy + uv * cropSharp.zw);
            fragColor = vec4(s.rgb, 1.0) * clear * qt_Opacity;
            return;
        }
        float inside = 1.0 - smoothstep(-70.0, 30.0, openDist - front);
        if (inside <= 0.001) { fragColor = vec4(0.0); return; }
        float behind = max(0.0, front - openDist);
        float fog = exp(-behind / 260.0) * (1.0 - clear * clear);
        vec3 crisp = texture(sharp, cropSharp.xy + uvz * cropSharp.zw).rgb;
        vec3 misted = frosted(soft, cropSoft, uvz, 3.2);
        vec3 c = mix(crisp, misted, smoothstep(0.0, 1.0, fog));
        float rim = exp(-pow((openDist - front) / 36.0, 2.0)) * sin(PI * clear);
        c = mix(c, vec3(0.95), rim * 0.12);
        fragColor = vec4(c, 1.0) * inside * qt_Opacity;
        return;
    }

    float clearZones = max(zone(px, clockBox, 40.0), zone(px, pillBox, 56.0));
    float dist = length(px - pill);
    float reach = 0.62 * diag;
    float ring = max(max(ripple(keyAge.x, dist, reach), ripple(keyAge.y, dist, reach)),
                     max(ripple(keyAge.z, dist, reach), ripple(keyAge.w, dist, reach)));
    float evaporated = 1.0 - smoothstep(-200.0, 60.0, dist - front * 1.08);

    float amount = frost * (0.5 + 0.5 * uneven);
    amount *= 1.0 - 0.82 * clearZones;
    amount *= 1.0 - 0.7 * ring;
    amount *= 1.0 - evaporated;
    amount = clamp(amount, 0.0, 1.0);

    vec2 toPill = dist > 0.5 ? (px - pill) / dist : vec2(0.0);
    vec2 uvr = clamp(uv - toPill * ring * 3.0 / size, vec2(0.0), vec2(1.0));
    vec4 s = texture(sharp, cropSharp.xy + uvr * cropSharp.zw);
    vec3 c = s.rgb;
    if (amount > 0.002) {
        vec3 fr = frosted(soft, cropSoft, uvr, 2.4 + 1.4 * uneven);
        c = mix(s.rgb, fr, smoothstep(0.0, 1.0, amount));
    }
    c += vec3(ring * 0.035 * frost);
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
