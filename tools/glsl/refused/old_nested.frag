#version 300 es
precision highp float;
out vec4 color;
void main() { float x[2][2]; x[0][0] = 1.0; color = vec4(x[0][0]); }
