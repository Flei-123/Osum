#version 450
// every way to choose a level, one per column of the picture
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 color;
layout(set = 0, binding = 0) uniform sampler2D image;
void main() {
    vec2 at = uv * vec2(8.0, 3.0);
    float level = floor(at.y) + 0.5;
    int column = int(at.x);
    vec2 place = fract(at) * 0.9 + 0.05;
    if (column == 0) color = textureLod(image, place, level);
    else if (column == 1) color = textureGrad(image, place, vec2(exp2(level) / textureSize(image, 0).x, 0.0), vec2(0.0));
    else if (column == 2) color = texelFetch(image, ivec2(place * vec2(textureSize(image, int(level)))), int(level));
    else if (column == 3) color = textureGather(image, place, 1);
    else if (column == 4) color = textureLodOffset(image, place, level, ivec2(3, -2));
    else if (column == 5) color = vec4(textureQueryLevels(image) / 8.0, textureSize(image, int(level)) / 32.0, 1.0);
    else if (column == 6) color = texelFetchOffset(image, ivec2(4, 5) >> int(level), int(level), ivec2(1, 0));
    else color = textureLod(image, place * 2.0 - 0.5, level);
}
