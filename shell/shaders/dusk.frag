#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 sky0;
    vec4 sky1;
    vec4 sky2;
    vec4 sky3;
    vec4 sky4;
    vec4 sky5;
    vec4 starCol;
    vec4 haloCol;
    vec4 moonTop;
    vec4 moonBot;
    vec4 cloud0;
    vec4 cloud1;
    vec4 cloud2;
    vec4 meteorCol;
    vec4 farHills;
    vec4 midHills;
    vec4 townCol;
    vec4 groundCol;
    vec4 winCol;
    vec2 size;
    float t;
};

float hash21(vec2 p) {
    p = fract(p * vec2(127.1, 311.7));
    p += dot(p, p + 34.53);
    return fract(p.x * p.y);
}

vec3 skyGrad(float y) {
    vec3 c = mix(sky0.rgb, sky1.rgb, smoothstep(0.00, 0.30, y));
    c = mix(c, sky2.rgb, smoothstep(0.30, 0.48, y));
    c = mix(c, sky3.rgb, smoothstep(0.48, 0.58, y));
    c = mix(c, sky4.rgb, smoothstep(0.58, 0.65, y));
    c = mix(c, sky5.rgb, smoothstep(0.65, 0.74, y));
    return c;
}

float cloudSoft(vec2 uv, float cy, float cw, float ch, float phase, float speed) {
    float cx = fract(phase + t * speed) * (1.0 + cw) - cw * 0.5;
    vec2 d = vec2((uv.x - cx) / max(cw * 0.5, 0.01), (uv.y - cy) / max(ch * 0.5, 0.005));
    float puff = exp(-dot(d, d) * 1.45)
               + 0.65 * exp(-dot(d - vec2(-0.45, 0.12), d - vec2(-0.45, 0.12)) * 2.1)
               + 0.55 * exp(-dot(d - vec2(0.48, 0.08), d - vec2(0.48, 0.08)) * 2.3);
    return clamp(puff * 0.62, 0.0, 1.0);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float aspect = size.x / max(size.y, 1.0);
    float px = 1.5 / max(size.y, 1.0);

    vec3 col = skyGrad(uv.y);

    vec2 scell = floor(uv * vec2(90.0, 50.0));
    vec2 sf = fract(uv * vec2(90.0, 50.0)) - 0.5;
    float sh = hash21(scell);
    if (sh > 0.91 && uv.y < 0.55) {
        vec2 off = vec2(hash21(scell + 2.7), hash21(scell + 9.3)) - 0.5;
        float d = length(sf - off * 0.55);
        float tw = 0.4 + 0.6 * sin(t * (0.5 + fract(sh * 23.1) * 1.1) + sh * 35.0);
        float s = (1.0 - smoothstep(0.0, 0.14, d)) * tw * (1.0 - smoothstep(0.12, 0.55, uv.y));
        col += starCol.rgb * s * 0.9;
    }

    vec2 moonC = vec2(0.76, 0.185);
    vec2 md = vec2((uv.x - moonC.x) * aspect, uv.y - moonC.y);
    float mDist = length(md);
    float mRad = 0.055;
    col += haloCol.rgb * exp(-mDist * mDist / (mRad * mRad * 9.0)) * 0.16;
    float mMask = smoothstep(mRad + px, mRad - px, mDist);
    vec3 mGrad = mix(moonTop.rgb, moonBot.rgb, clamp((md.y / mRad) * 0.5 + 0.5, 0.0, 1.0));
    col = mix(col, mGrad, mMask);

    col = mix(col, cloud0.rgb, cloudSoft(uv, 0.26, 0.34, 0.055, 0.12, 0.0055) * 0.22);
    col = mix(col, cloud1.rgb, cloudSoft(uv, 0.36, 0.44, 0.065, 0.49, 0.0040) * 0.18);
    col = mix(col, cloud2.rgb, cloudSoft(uv, 0.20, 0.28, 0.040, 0.83, 0.0032) * 0.15);

    float mPeriod = 22.0;
    float mCycle = floor(t / mPeriod);
    float mPhase = fract(t / mPeriod);
    if (mPhase < 0.045) {
        float mp = mPhase / 0.045;
        vec2 start = vec2(0.18 + hash21(vec2(mCycle, 3.1)) * 0.48, 0.06 + hash21(vec2(mCycle, 8.7)) * 0.18);
        vec2 dir = normalize(vec2(0.95, 0.32));
        vec2 head = start + dir * (mp * 0.18);
        vec2 rel = vec2((uv.x - head.x) * aspect, uv.y - head.y);
        float along = dot(rel, -dir);
        float perp = abs(dot(rel, vec2(-dir.y, dir.x)));
        float streak = (1.0 - smoothstep(0.0, 0.0028, perp)) * (1.0 - smoothstep(0.0, 0.11, along)) * step(0.0, along);
        float env = sin(mp * 3.14159265);
        col += meteorCol.rgb * streak * env * 0.9;
    }

    float farY = 0.72 - 0.035 * sin(uv.x * 4.2 + 0.5) - 0.018 * sin(uv.x * 8.5 - 1.1);
    col = mix(col, farHills.rgb, smoothstep(farY - px, farY + px, uv.y));

    float midY = 0.81 - 0.025 * sin(uv.x * 3.4 - 0.3) - 0.012 * cos(uv.x * 7.2 + 1.4);
    float midMask = smoothstep(midY - px, midY + px, uv.y);

    float townMask = 0.0;
    float winGlow = 0.0;
    if (uv.x > 0.49 && uv.x < 0.97 && uv.y > 0.68 && uv.y < 0.88) {
        float bx = (uv.x - 0.50) / 0.021;
        float bi = floor(bx);
        float bf = fract(bx);
        float hr = hash21(vec2(bi, 1.7));
        float hr2 = hash21(vec2(bi, 5.3));
        float bw = 0.48 + hr * 0.36;
        float tall = step(0.84, hr);
        float bh = mix(0.020 + hr2 * 0.024, 0.058 + hr2 * 0.028, tall);
        float base = 0.795 + 0.008 * sin(bi * 0.7);
        float topY = base - bh;
        float inX = step(0.06, bf) * step(bf, 0.06 + bw);
        float roof = (1.0 - tall) * step(0.5, fract(bi * 0.5)) * (1.0 - abs((bf - (0.06 + bw * 0.5)) / max(bw * 0.5, 0.01))) * 0.012;
        if (inX > 0.5 && uv.y >= topY - roof && uv.y <= base + 0.04) {
            townMask = 1.0;
            vec2 wg = vec2((bf - 0.06) / max(bw, 0.01) * 3.0, (uv.y - topY) / max(bh, 0.01) * 5.0);
            vec2 wi = floor(wg);
            vec2 wf = fract(wg);
            float wh = hash21(vec2(bi * 13.0 + wi.x, wi.y + 4.0));
            if (wh > 0.68 && uv.y > topY + 0.004 && uv.y < base - 0.004 && wf.x > 0.28 && wf.x < 0.72 && wf.y > 0.25 && wf.y < 0.75) {
                float blink = smoothstep(0.15, 0.85, sin(t * 0.22 + wh * 40.0) * 0.5 + 0.5);
                winGlow = blink * 0.88;
            }
        }
    }
    col = mix(col, townCol.rgb, townMask);
    col = mix(col, winCol.rgb, winGlow);
    col = mix(col, midHills.rgb, midMask * (1.0 - townMask * 0.55));

    float gndY = 0.895 - 0.018 * sin(uv.x * 3.2 + 0.4);
    col = mix(col, groundCol.rgb, smoothstep(gndY - px, gndY + px, uv.y));

    vec2 puv = vec2(uv.x - t * 0.024, uv.y - t * 0.036);
    vec2 pcell = floor(puv * vec2(12.0, 8.0));
    vec2 pf = fract(puv * vec2(12.0, 8.0)) - 0.5;
    float ph = hash21(pcell);
    if (ph > 0.80) {
        vec2 drift = vec2(sin(t * 0.7 + ph * 20.0) * 0.16, cos(t * 0.5 + ph * 14.0) * 0.10);
        vec2 pd = (pf - drift) * vec2(aspect, 1.0);
        float ang = t * (0.8 + ph) + ph * 6.28;
        float ca = cos(ang), sa = sin(ang);
        vec2 pr = vec2(ca * pd.x - sa * pd.y, sa * pd.x + ca * pd.y);
        float petal = 1.0 - smoothstep(0.015, 0.055, length(pr * vec2(1.0, 2.2)));
        col = mix(col, cloud0.rgb * 1.15, petal * 0.65);
    }

    float dither = hash21(uv * size) - 0.5;
    col += dither / 255.0;
    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * qt_Opacity;
}
