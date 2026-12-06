#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 accent;
    vec4 coolTint;
    vec2 size;
    vec2 center;
    float mode;
    float tIn;
    float tMark;
    float tOut;
};

const float PI = 3.14159265;

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 px = uv * size;
    float sMin = max(min(size.x, size.y), 1.0);
    vec2 dp = px - center;
    vec2 p = dp / sMin;
    float rPx = length(dp);
    float rNorm = length(p);
    vec3 rgb = vec3(0.0);
    float alpha = 0.0;

    if (mode < 0.5) {
        vec2 scDp = px - size * 0.5;
        vec2 scP = scDp / sMin;
        float scR = length(scP);
        float vig = smoothstep(0.12, 0.92, scR);
        float dim = clamp(tIn * (0.76 + 0.20 * vig) + tMark * 0.16, 0.0, 0.96);
        alpha = mix(dim, 1.0, smoothstep(0.0, 0.55, tOut));
        vec3 powerCol = mix(vec3(0.95, 0.97, 1.0), coolTint.rgb, 0.18 + 0.14 * tMark);
        float ringScale = 1.0 - 0.10 * tMark;
        float iconR = 27.0 * ringScale;
        float dIcon = rPx - iconR;
        float halo = exp(-(dIcon * dIcon) / 95.0) * tIn * (1.0 - 0.60 * tMark) * (1.0 - smoothstep(0.0, 0.65, tOut));
        float poolR = mix(0.32, 0.12, tMark);
        float pool = exp(-dot(p, p) / max(poolR * poolR, 0.0004)) * tIn * (1.0 - 0.55 * tMark) * (1.0 - smoothstep(0.0, 0.65, tOut)) * 0.22;
        float ry = mix(0.28, 0.0022, smoothstep(0.0, 0.52, tOut));
        float rx = mix(0.56, 0.0038, smoothstep(0.18, 0.88, tOut));
        float fd = length(vec2(scP.x / max(rx, 0.001), scP.y / max(ry, 0.001)));
        float iris = exp(-fd * fd * 2.2);
        float dotGlow = 0.32 * exp(-scR / mix(0.11, 0.015, tOut));
        float ext = smoothstep(0.0, 0.20, tOut) * (1.0 - smoothstep(0.35, 0.96, tOut));
        rgb = powerCol * (pool + halo * 0.28 + (iris * 0.62 + dotGlow * 0.30) * ext);
    } else if (mode < 1.5) {
        float dim = clamp(tIn * 0.78 + tMark * 0.16, 0.0, 0.94);
        alpha = mix(dim, 1.0, smoothstep(0.0, 0.45, tOut));
        float sc = 1.0 - 0.14 * tOut;
        float ringR = 27.0 * sc;
        float dR = rPx - ringR;
        float ang = atan(dp.y, dp.x);
        float sweepRad = (60.0 + 240.0 * tIn) * (PI / 180.0);
        float startAng = -0.5 * PI + tMark * 540.0 * (PI / 180.0);
        float headAng = startAng + sweepRad;
        float behind = mod(headAng - ang + 2.0 * PI, 2.0 * PI);
        float inArc = (1.0 - smoothstep(sweepRad - 0.08, sweepRad + 0.12, behind)) * smoothstep(-0.08, 0.06, behind);
        float arcPos = 1.0 - clamp(behind / max(sweepRad, 0.1), 0.0, 1.0);
        float head = exp(-(behind * behind) / 0.14) * smoothstep(-0.06, 0.04, behind);
        float comet = (0.16 + 0.84 * arcPos * arcPos) * inArc + head * 0.55;
        float track = exp(-(dR * dR) / 14.0);
        float glow = 0.26 * exp(-(dR * dR) / 105.0);
        float env = tIn * (1.0 - tOut);
        rgb = mix(vec3(1.0), accent.rgb, 0.32) * (track * 0.52 + glow * 0.55) * comet * env;
    } else if (mode < 2.5) {
        float ny = abs(uv.y - 0.5) * 2.0;
        float close = clamp(tIn * 0.55 + tMark * 0.20 + tOut * 0.25, 0.0, 1.0);
        float edge = 1.0 - close * 1.25;
        float curtain = smoothstep(edge - 0.35, edge + 0.15, ny);
        alpha = clamp(max(curtain * clamp(tIn * 1.15, 0.0, 1.0), smoothstep(0.0, 0.70, tOut)), 0.0, 1.0);
        vec3 base = mix(coolTint.rgb * 0.08, vec3(0.0), smoothstep(0.20, 1.0, tOut));
        float breathe = 0.7 + 0.3 * sin(PI * tMark);
        float lunar = exp(-dot(p, p) / 0.055) * tIn * (1.0 - tOut) * 0.16 * breathe;
        rgb = base * alpha + mix(vec3(0.88, 0.92, 1.0), coolTint.rgb, 0.25) * lunar;
    } else {
        float halfW = max(size.x * 0.5, 1.0);
        float ax = abs(px.x - halfW);
        float edgeX = mix(halfW + 48.0, halfW * 0.14, clamp(tIn, 0.0, 1.0)) * (1.0 - clamp(tMark, 0.0, 1.0));
        float d = ax - edgeX;
        float door = smoothstep(-0.75, 0.75, d);
        float paneFrac = clamp(d / halfW, 0.0, 1.0);
        float bevel = exp(-max(d, 0.0) / 16.0) * (1.0 - tOut);
        vec3 glass = vec3(0.035, 0.035, 0.05);
        vec3 baseCol = mix(glass * (1.15 - 0.30 * paneFrac) + vec3(0.04 * bevel), vec3(0.0), clamp(tOut, 0.0, 1.0));
        float doorA = mix(0.92, 1.0, max(tMark * 0.65, tOut)) * door;
        float lit = px.x < halfW ? 1.0 : 0.72;
        float rim = exp(-(d / 1.4) * (d / 1.4)) * lit * (1.0 - tOut) * (1.0 - 0.85 * tMark) * smoothstep(0.0, 0.08, tIn);
        float shD = max(-d, 0.0) / 28.0;
        float shA = 0.22 * exp(-shD * shD) * step(d, 0.0) * smoothstep(0.0, 0.12, tIn) * (1.0 - tMark);
        float lt = clamp((tMark - 0.65) / 0.35, 0.0, 1.0);
        float latch = sin(PI * lt) * (1.0 - tOut);
        float vy = abs(uv.y - 0.5) * 2.0;
        float reach = 1.0 - smoothstep(0.0, 0.25 + 0.75 * lt, vy);
        float seam = exp(-(ax / 1.5) * (ax / 1.5)) + 0.22 * exp(-(ax / 12.0) * (ax / 12.0));
        rgb = baseCol * doorA + vec3(0.32 * rim) + mix(vec3(1.0), accent.rgb, 0.18) * (seam * reach * latch * 0.65);
        alpha = clamp(doorA + shA * (1.0 - doorA) + rim * 0.2, 0.0, 1.0);
    }

    float last = smoothstep(0.80, 1.0, tOut);
    rgb = mix(rgb, vec3(0.0), last);
    alpha = max(alpha, last);
    fragColor = vec4(rgb, alpha) * qt_Opacity;
}
