#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 axis;
    vec2 strengths;
    float reach;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    float t = dot(qt_TexCoord0, axis);
    vec2 alpha = smoothstep(0.0, max(reach, 0.0001), vec2(t, 1.0 - t));
    vec2 edges = 1.0 - alpha * alpha;
    fragColor = texture(source, qt_TexCoord0) * (qt_Opacity * (1.0 - dot(edges, strengths)));
}
