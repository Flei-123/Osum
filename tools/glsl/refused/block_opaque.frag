#version 320 es
precision highp float;
in Passed { sampler2D picture; } passed;
out vec4 color;
void main() { color = vec4(1); }
