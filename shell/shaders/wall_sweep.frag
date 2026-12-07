#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec2 origin;
    float t;
    float angle;
    vec4 cropA;
    vec4 cropB;
};
layout(binding = 1) uniform sampler2D before;
layout(binding = 2) uniform sampler2D after;

const float PI = 3.14159265;
const float MAX_LOD = 5.0;
const float BAND = 0.16;
const float EDGE = 0.045;

vec3 frosted(sampler2D tex, vec4 crop, vec2 uv, vec2 dir, float lod) {
    vec2 uvc = crop.xy + uv * crop.zw;
    vec3 c = texture(tex, uvc, lod).rgb;
    if (lod > 0.25) {
        vec2 tangent = vec2(-dir.y, dir.x);
        vec2 reach = exp2(lod) * 0.6 / size * crop.zw;
        vec2 o1 = (tangent * 0.866 + dir * 0.5) * reach;
        vec2 o2 = (tangent * -0.866 + dir * 0.5) * reach;
        vec2 o3 = -dir * reach;
        vec3 sum = c + texture(tex, uvc + o1, lod).rgb + texture(tex, uvc + o2, lod).rgb + texture(tex, uvc + o3, lod).rgb;
        c = sum * 0.25;
    }
    return c;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 px = uv * size;
    vec2 dir = vec2(cos(angle), sin(angle));
    float extent = max(1.0, abs(dir.x) * size.x + abs(dir.y) * size.y);
    float u = 0.5 + dot(px - size * 0.5, dir) / extent;

    float s = t * t * (3.0 - 2.0 * t);
    float env = max(0.0, sin(PI * t));
    float front = mix(-BAND, 1.0 + BAND, s);
    float ahead = u - front;
    float k = 1.0 - smoothstep(-EDGE, EDGE, ahead);

    float lodA = MAX_LOD * env * exp(-max(ahead, 0.0) / 0.28) * smoothstep(-EDGE, 0.0, ahead);
    float lodB = MAX_LOD * env * exp(-max(-ahead, 0.0) / 0.12);

    vec4 a = texture(before, cropA.xy + uv * cropA.zw);
    vec4 b = texture(after, cropB.xy + uv * cropB.zw);
    vec3 rgbA = a.rgb;
    vec3 rgbB = b.rgb;
    if (k < 0.999) rgbA = frosted(before, cropA, uv, dir, lodA);
    if (k > 0.001) rgbB = frosted(after, cropB, uv, dir, lodB);

    vec3 c = mix(rgbA, rgbB, k);
    float haze = env * exp(-max(ahead, 0.0) / 0.2) * step(0.0, ahead) * 0.035;
    c = mix(c, vec3(1.0), haze);

    float dpx = ahead * extent;
    float line = exp(-(dpx * dpx) / 1.4);
    float glow = exp(-(dpx * dpx) / 420.0);
    float along = 0.75 + 0.25 * sin(dot(px, vec2(dir.y, -dir.x)) / max(size.x, size.y) * PI * 2.0 + t * PI);
    c += vec3(env * along * (line * 0.32 + glow * 0.05));

    fragColor = vec4(c, mix(a.a, b.a, k)) * qt_Opacity;
}
