#version 450
// the distance between two pixels is half a texel, one, two and four: whole levels
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 color;
layout(set = 0, binding = 0) uniform sampler2D image;
void main() {
    vec2 pixel = uv * vec2(64.0, 48.0);
    vec4 near = texture(image, pixel / 64.0), one = texture(image, pixel / 32.0), two = texture(image, pixel / 16.0), four = texture(image, pixel / 32.0, 2.0);
    float lod = textureQueryLod(image, pixel / 8.0).y;
    int column = int(uv.x * 5.0);
    color = column == 0 ? near : column == 1 ? one : column == 2 ? two : column == 3 ? four : vec4(lod / 4.0);
}
