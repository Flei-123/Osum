#version 320 es
precision highp float;
struct Pair { vec2 a; float b; };
in vec4 tint[];
layout(quads, fractional_odd_spacing, cw) in;
in Across { vec3 normal; } across[];
patch in vec4 whole;
patch in Pair pair;
patch in Shared { mat2 turn; float weights[3]; } shared_by_all;
in gl_PerVertex { vec4 gl_Position; } gl_in[gl_MaxPatchVertices];
out vec4 color;
flat out int index;
void main() {
    vec4 left = mix(gl_in[0].gl_Position, gl_in[1].gl_Position, gl_TessCoord.y);
    vec4 right = mix(gl_in[2].gl_Position, gl_in[3].gl_Position, gl_TessCoord.y);
    gl_Position = mix(left, right, gl_TessCoord.x);
    gl_Position.xy = shared_by_all.turn * gl_Position.xy + pair.a * pair.b * shared_by_all.weights[gl_PrimitiveID % 3];
    color = tint[gl_PatchVerticesIn - 1] * whole + gl_TessLevelOuter[2] * gl_TessLevelInner[1] + vec4(across[2].normal, 1.0);
    index = gl_PrimitiveID;
}
