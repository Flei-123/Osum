#version 450
layout(location = 0) in vec4 vcol;
layout(location = 0) out vec4 o;
void main() { o = vec4(gl_PointCoord, vcol.b, 1.0) * vcol.r; }
