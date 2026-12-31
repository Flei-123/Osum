#version 300 es
in vec4 pos; uniform vec4 a, b;
invariant out vec4 color;
void main() { gl_Position = pos; color = pos * a + b; }
