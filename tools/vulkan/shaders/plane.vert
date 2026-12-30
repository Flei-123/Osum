#version 450
layout(location = 0) out vec2 uv;
layout(location = 1) flat out int plane;
void main() {
    int corner = gl_VertexIndex % 3;
    plane = gl_VertexIndex / 3;
    uv = vec2(corner & 1, corner >> 1) * 2.0;
    // the first plane leaves the view at both ends, the others lie at the ends
    float depth = plane == 0 ? uv.x * 2.0 - 0.5 : float(plane - 1);
    gl_Position = vec4(uv * 2.0 - 1.0, depth, 1.0);
}
