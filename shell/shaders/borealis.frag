#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 sky0;
    vec4 sky1;
    vec4 sky2;
    vec4 c0;
    vec4 c1;
    vec4 c2;
    vec4 farRidge;
    vec4 nearRidge;
    vec4 rimCol;
    vec4 starCol;
    vec2 size;
    float t;
};

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float curtain(vec2 uv, float x0, float w, float baseY, float seed, float speed, float sway) {
    float dx = sin(t * speed) * sway;
    float lx = (uv.x - x0 - dx) / max(w, 0.01);
    if (lx <= 0.0 || lx >= 1.0) return 0.0;
    float taper = sin(lx * 3.14159265);
    float wave = 0.06 * sin(lx * 6.4 + seed + t * speed * 1.4)
               + 0.03 * sin(lx * 13.0 - seed * 1.7 + t * speed * 0.9);
    float bot = baseY + wave;
    float dy = bot - uv.y;
    if (dy < -0.02) return 0.0;
    float ray = 0.52 + 0.28 * sin(lx * 54.0 + seed * 4.1 + t * speed * 2.2)
              + 0.20 * sin(lx * 112.0 - seed * 7.3 - t * speed * 1.5);
    float vert = smoothstep(-0.015, 0.035, dy) * exp(-max(dy, 0.0) * 4.6);
    float pulse = 0.78 + 0.22 * sin(t * speed * 1.6 + seed);
    return pow(max(taper, 0.0), 0.75) * vert * ray * pulse;
}

float ridgeY(float x, float base, float rise, float seed) {
    return base - rise * (0.55 * sin(x * 5.1 + seed) + 0.30 * sin(x * 12.7 + seed * 2.0) + 0.15 * sin(x * 29.0 + seed * 3.0));
}

void main() {
    vec2 uv = qt_TexCoord0;
    float px = 1.5 / max(size.y, 1.0);

    vec3 col = uv.y < 0.55
        ? mix(sky0.rgb, sky1.rgb, uv.y / 0.55)
        : mix(sky1.rgb, sky2.rgb, (uv.y - 0.55) / 0.45);

    vec2 scell = floor(uv * vec2(84.0, 48.0));
    vec2 sf = fract(uv * vec2(84.0, 48.0)) - 0.5;
    float sh = hash21(scell);
    if (sh > 0.92 && uv.y < 0.72) {
        vec2 off = vec2(hash21(scell + 1.3), hash21(scell + 7.1)) - 0.5;
        float d = length(sf - off * 0.55);
        float tw = 0.45 + 0.55 * sin(t * (0.6 + fract(sh * 31.7) * 1.2) + sh * 40.0);
        float star = (1.0 - smoothstep(0.0, 0.14, d)) * tw * (1.0 - smoothstep(0.25, 0.72, uv.y));
        col += starCol.rgb * star * 0.85;
    }

    float a0 = curtain(uv, 0.02, 0.78, 0.56, 1.3, 0.18, 0.045) * 0.78;
    float a1 = curtain(uv, 0.28, 0.70, 0.62, 4.1, 0.24, 0.055) * 0.58;
    float a2 = curtain(uv, 0.10, 0.62, 0.49, 7.7, 0.14, 0.038) * 0.44;
    col += c0.rgb * a0 + c1.rgb * a1 + c2.rgb * a2;

    float fy = ridgeY(uv.x, 0.86, 0.10, 2.2);
    float farMask = smoothstep(fy - px, fy + px, uv.y);
    float rimLine = exp(-abs(uv.y - fy) / max(px * 1.8, 0.001)) * 0.85;
    col = mix(col, farRidge.rgb, farMask) + rimCol.rgb * rimLine * (1.0 - farMask * 0.4);

    float ny = ridgeY(uv.x, 0.93, 0.07, 5.9);
    float nearMask = smoothstep(ny - px, ny + px, uv.y);
    col = mix(col, nearRidge.rgb, nearMask);

    float dither = hash21(uv * size) - 0.5;
    col += dither / 255.0;
    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * qt_Opacity;
}
