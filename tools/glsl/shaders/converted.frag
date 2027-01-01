#version 310 es
#extension GL_EXT_shader_implicit_conversions : require
precision highp float;
uniform int whole;
uniform uvec3 three;
out vec4 color;
float half_of(float x) { return x * 0.5; }
void main()
{
    vec3 v = three;
    color = vec4(v + whole, half_of(whole));
}
