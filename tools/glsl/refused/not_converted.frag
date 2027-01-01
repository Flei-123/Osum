#version 310 es
precision highp float;
uniform int whole;
out vec4 color;
void main() { float x = whole; color = vec4(x); }
