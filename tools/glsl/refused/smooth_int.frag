#version 300 es
precision highp float; in int which; out vec4 c; void main() { c = vec4(which); }
