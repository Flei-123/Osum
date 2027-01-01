#version 320 es
in vec4 place;
out Passed { vec2 where; flat int number; centroid vec3 color; } passed;
out Loose { vec4 wide; };
void main()
{
    passed.where = place.xy;
    passed.number = gl_VertexID;
    passed.color = place.xyz;
    wide = place;
    gl_Position = place;
}
