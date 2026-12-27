#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float radius;
    float blur;
    vec4 tint;
};

void main() {
    vec2 halfSize = size * 0.5;
    vec2 extent = max(halfSize - blur, vec2(0.0));
    float corner = max(radius + 1.0, blur * 0.82);
    vec2 d = abs(qt_TexCoord0 * size - halfSize) - extent + corner;
    float distanceToEdge = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - corner;
    float softness = blur * 1.05 + 0.5;
    float coverage = 1.0 - smoothstep(-softness, softness, distanceToEdge + 0.5 - blur * 0.25);
    fragColor = tint * (qt_Opacity * coverage * coverage);
}
