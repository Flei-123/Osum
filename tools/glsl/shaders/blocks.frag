#version 320 es
precision highp float;
in Passed { vec2 where; flat int number; centroid vec3 color; } passed;
in Loose { vec4 wide; };
out vec4 color;
void main() { color = vec4(passed.where, float(passed.number), passed.color.z) + wide; }
