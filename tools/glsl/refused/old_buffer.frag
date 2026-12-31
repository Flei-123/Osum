#version 300 es
precision highp float;
out vec4 color;
layout(std430) buffer B { vec4 x; };
void main() { color = x; }
