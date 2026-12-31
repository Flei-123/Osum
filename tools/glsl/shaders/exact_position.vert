attribute vec4 pos; uniform vec4 a, b;
invariant gl_Position;
void main() { gl_Position = pos * a + b; }
