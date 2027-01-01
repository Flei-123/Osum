#version 320 es
precision highp float;
in vec2 where;
out vec4 color;
void main() { vec2 copy = where; color = interpolateAtCentroid(copy).xyxy; }
