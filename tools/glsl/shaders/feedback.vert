#version 300 es
layout(location = 3) in ivec4 which; in mat3 turn; out highp vec3 place; flat out uvec2 bits; centroid out vec2 near;
uniform Lights { mediump vec4 color[4]; } lights;
void main() {
    int i = which.x + gl_VertexID + gl_InstanceID;
    place = transpose(turn) * vec3(1.0, float(i), 2.0); bits = floatBitsToUint(place.xy) >> 3; near = unpackHalf2x16(bits.x);
    gl_Position = lights.color[i & 3]; gl_PointSize = 4.0;
}
