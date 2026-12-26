// SPDX-License-Identifier: GPL-2.0-only
#version 450
layout(push_constant) uniform Scene { vec4 position[3]; vec4 color[3]; } scene;
layout(location = 0) out vec3 v_color;
void main()
{
    gl_Position = vec4(scene.position[gl_VertexIndex].xy, 0.0, 1.0);
    v_color = scene.color[gl_VertexIndex].rgb;
}
