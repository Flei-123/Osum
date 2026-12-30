#version 450
// every column of four pixels shows the four samples of one pixel, colors at the top and depth below
layout(set = 0, binding = 0) uniform sampler2DMS picture[2];
layout(location = 0) out vec4 o;
void main() {
    ivec2 at = ivec2(gl_FragCoord.xy);
    int which = at.y * 2 / textureSize(picture[0]).y;
    ivec2 from = ivec2(at.x, at.y % 24 + 12);
    o = which == 0 ? texelFetch(picture[0], from, at.x % textureSamples(picture[0])) : texelFetch(picture[1], from, at.x % 4).rrrr;
}
