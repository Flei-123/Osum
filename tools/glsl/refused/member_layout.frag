#version 300 es
precision mediump float; uniform B { layout(std140) float a; }; out vec4 c; void main() { c = vec4(a); }
