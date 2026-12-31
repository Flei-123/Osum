#version 310 es
// a counter as a parameter: a pointer into a buffer, which SPIR-V allows only with an extension, so spirv-val is not asked
precision highp float;
layout(location = 0) out vec4 color;
layout(binding = 1) uniform atomic_uint one;
layout(binding = 1) uniform atomic_uint row[3];
uint up(atomic_uint c) { return atomicCounterIncrement(c); }
uint both(atomic_uint c[3]) { return up(c[0]) + up(c[1]) + atomicCounter(c[2]); }
void main() { color = vec4(up(one) + up(row[1]) + both(row)); }
