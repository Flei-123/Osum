#version 450
layout(location = 2) flat in vec4 corner;
layout(location = 0) out vec4 o;
void main() { o = corner; }
