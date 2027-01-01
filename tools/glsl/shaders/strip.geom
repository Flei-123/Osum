#version 310 es
#extension GL_EXT_geometry_shader : require
#extension GL_EXT_geometry_point_size : require
precision highp float;
in vec4 color[];
in Around { vec3 normal; } around[3];
layout(triangles, invocations = 2) in;
layout(max_vertices = 6) out;
layout(triangle_strip) out;
out vec4 tint;
out Across { vec3 normal; } across;
void corner(int i) {
    EmitVertex();
    tint = color[i] + float(gl_in.length());
}
void main() {
    for (int i = 0; i < gl_in.length(); i++) {
        gl_Position = gl_in[i].gl_Position + float(gl_InvocationID);
        gl_PointSize = gl_in[i].gl_PointSize;
        gl_Layer = gl_InvocationID;
        gl_PrimitiveID = gl_PrimitiveIDIn;
        across.normal = around[i].normal;
        corner(i);
    }
    EndPrimitive();
}
