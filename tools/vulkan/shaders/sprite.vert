#version 450
layout(location = 0) in vec2 pos;
layout(location = 1) in vec4 col; // the size in place of alpha
layout(location = 0) out vec4 vcol;
void main() {
    gl_Position = vec4(pos, 0.0, 1.0);
    gl_PointSize = col.a;
    vcol = vec4(col.rgb, 1.0);
}
