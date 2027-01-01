#version 320 es
precision highp float;
sample in vec4 each;
in vec2 where;
out vec4 color;
void main()
{
    color = each + vec4(interpolateAtCentroid(where), interpolateAtOffset(where, vec2(0.25, -0.25)));
    color.xy += interpolateAtSample(where, gl_SampleID) + gl_SamplePosition;
    gl_SampleMask[0] = gl_SampleMaskIn[0] & 3;
}
