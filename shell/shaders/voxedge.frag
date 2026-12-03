#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float radius;
    float bandHeight;
    float sideDepth;
    float rise;
    float brightness;
    float level;
    float onset;
    float sweep;
    float sweepAlpha;
    float contrast;
    float light;
    vec4 tint;
    vec4 tint2;
};

void main() {
    vec2 px = qt_TexCoord0 * size;
    float w = max(size.x, 1.0);
    float h = max(size.y, 1.0);
    float r = clamp(radius, 0.0, min(w * 0.5, h));

    vec2 pCorner = vec2(abs(px.x - w * 0.5) - (w * 0.5 - r), px.y - (h - r));
    float dCorner = length(max(pCorner, 0.0)) + min(max(pCorner.x, pCorner.y), 0.0) - r;
    float insideMask = 1.0 - smoothstep(-0.75, 0.75, dCorner);
    if (insideMask <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    float fromBottom = max(h - px.y, 0.0);
    float fromSide = max(min(px.x, w - px.x), 0.0);
    float edgeDist = max(-dCorner, 0.0);

    float yScaled = fromBottom / max(rise, 0.2);
    float vNorm = clamp(yScaled / h, 0.0, 1.0);
    float vInv = 1.0 - vNorm;
    float sideVert = vInv * vInv;

    float sNorm = clamp(fromSide / max(sideDepth, 1.0), 0.0, 1.0);
    float sInv = 1.0 - sNorm;
    float sideHoriz = mix(sInv * sInv, sInv * sInv * sInv, 0.25) * 0.85;
    float sideMist = sideHoriz * sideVert;

    float bNorm = clamp(yScaled / max(bandHeight, 1.0), 0.0, 1.0);
    float bInv = 1.0 - bNorm;
    float bottomMist = mix(bInv * bInv, bInv * bInv * bInv, 0.4) * 0.70;

    float mistAlpha = bottomMist + sideMist * (1.0 - bottomMist);

    float rimWidth = mix(2.5, 4.0, contrast);
    float rimFade = vInv * sqrt(max(vInv, 0.0));
    float rimBase = (1.0 - smoothstep(0.0, rimWidth, edgeDist)) * rimFade;
    float rimStrength = mix(0.28 + 0.18 * level + 0.34 * onset, 0.92, contrast);

    float sweepOn = sweepAlpha * step(0.001, sweep) * step(sweep, 0.999);
    float sweepCenter = mix(-0.18, 1.18, sweep) * w;
    float sweepHalf = max(w * 0.16, 48.0);
    float sx = (px.x - sweepCenter) / sweepHalf;
    float sweepX = exp(-sx * sx);
    float sweepLine = 1.0 - smoothstep(0.0, 3.5, edgeDist);
    float sweepHalo = exp(-edgeDist / 14.0) * 0.36;
    float sweepBand = 1.0 - smoothstep(0.0, max(bandHeight * 0.75, 24.0), fromBottom);
    float sweepHit = sweepOn * sweepX * (sweepLine * 0.92 + sweepHalo) * sweepBand;

    float bodyAlpha = clamp(mistAlpha * brightness + rimBase * rimStrength, 0.0, 0.92);
    float totalAlpha = clamp(bodyAlpha + sweepHit * (1.0 - bodyAlpha * 0.45), 0.0, 1.0);

    vec3 baseRgb = mix(tint.rgb, tint2.rgb, clamp(0.08 + 0.28 * vNorm + 0.16 * level + 0.14 * onset, 0.0, 0.55));
    vec3 mistRgb = mix(baseRgb, vec3(1.0), mix(0.16, 0.0, light) * (1.0 - 0.5 * contrast));
    vec3 sweepRgb = mix(tint.rgb, vec3(1.0), mix(0.75, 0.35, light));
    float sweepMix = totalAlpha > 0.001 ? clamp(sweepHit / totalAlpha, 0.0, 1.0) : 0.0;
    vec3 rgb = mix(mistRgb, sweepRgb, sweepMix);

    float finalAlpha = totalAlpha * insideMask * qt_Opacity;
    fragColor = vec4(rgb * finalAlpha, finalAlpha);
}
