#pragma STDGL invariant(all)
attribute vec4 pos; uniform vec4 a, b; varying vec4 color;
void main() { gl_Position = pos; color = pos * a + b; }
