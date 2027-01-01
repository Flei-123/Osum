#version 320 es
precision highp float;
in vec3 a;
out vec4 color;
void main()
{
    precise vec3 sum = a * a.y + a.z;
    color = vec4(fma(sum, a, a), 1.0);
}
