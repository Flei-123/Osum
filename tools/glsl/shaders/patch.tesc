#version 320 es
#extension GL_EXT_tessellation_point_size : require
precision highp float;
struct Pair { vec2 a; float b; };
in vec4 color[];
in Around { vec3 normal; flat int index; } around[];
layout(vertices = 4) out;
out vec4 tint[];
out Across { vec3 normal; } across[];
patch out vec4 whole;
patch out Pair pair;
patch out Shared { mat2 turn; float weights[3]; } shared_by_all;
void main() {
    tint[gl_InvocationID] = color[gl_InvocationID] * float(color.length());
    across[gl_InvocationID].normal = around[gl_InvocationID].normal + float(around[0].index);
    gl_out[gl_InvocationID].gl_Position = gl_in[gl_InvocationID].gl_Position;
    gl_out[gl_InvocationID].gl_PointSize = gl_in[gl_InvocationID].gl_PointSize;
    barrier();
    if (gl_InvocationID == 0) {
        whole = tint[3] + tint[gl_PatchVerticesIn - 1];
        pair.a = gl_out[1].gl_Position.xy;
        pair.b = float(gl_PrimitiveID + tint.length());
        shared_by_all.turn = mat2(1.0);
        for (int i = 0; i < 3; i++) shared_by_all.weights[i] = float(i);
        gl_TessLevelOuter[0] = 2.0;
        gl_TessLevelOuter[gl_PatchVerticesIn - 3] = gl_MaxTessGenLevel > 32 ? 3.0 : 1.0;
        gl_TessLevelInner = float[2](4.0, 5.0);
        gl_BoundingBox[0] = vec4(-1.0);
        gl_BoundingBox[1] = vec4(1.0);
    }
}
