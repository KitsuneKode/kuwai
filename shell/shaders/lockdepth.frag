#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float dim;
    float shade;
    float full;
    float reach;
    vec4 crop;
    vec4 maskCrop;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D mask;

void main() {
    vec2 uv = qt_TexCoord0;
    float at = uv.y / max(reach, 0.001);
    float knee = full + (1.0 - full) * 0.5;
    float dark = at <= full ? shade
        : at <= knee ? mix(shade, shade * 0.4, (at - full) / max(knee - full, 0.001))
        : at < 1.0 ? mix(shade * 0.4, 0.0, (at - knee) / max(1.0 - knee, 0.001)) : 0.0;
    vec3 rgb = texture(source, crop.xy + uv * crop.zw).rgb * (1.0 - dim) * (1.0 - dark);
    float a = texture(mask, maskCrop.xy + uv * maskCrop.zw).a * qt_Opacity;
    fragColor = vec4(rgb * a, a);
}
