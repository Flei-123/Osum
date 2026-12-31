#version 300 es
precision mediump float; uniform samplerCube t; out vec4 c; void main() { c = textureOffset(t, vec3(1.0), ivec3(1)); }
