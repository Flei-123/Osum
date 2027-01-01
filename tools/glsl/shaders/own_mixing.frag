#version 310 es
#extension GL_KHR_blend_equation_advanced : require
layout(blend_support_all_equations) out;
in highp vec4 color;
out highp vec4 mixed;
void main() { mixed = color; }
