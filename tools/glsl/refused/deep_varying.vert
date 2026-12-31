#version 300 es
struct A { float x; }; struct B { A a; }; out B b; void main() { b.a.x = 1.0; gl_Position = vec4(1.0); }
