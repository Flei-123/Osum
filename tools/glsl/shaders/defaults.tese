#version 310 es
#extension GL_ANDROID_extension_pack_es31a : require
layout(isolines, point_mode) in;
void main() { gl_Position = gl_in[0].gl_Position * gl_TessCoord.x; }
