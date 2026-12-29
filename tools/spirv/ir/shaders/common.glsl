// self-checking shaders: r.x collects the failed checks, r.y counts them (tools/spirv/ir/run.fi)
layout(location = 0) in vec4 v;
layout(location = 1) flat in ivec4 k;
layout(location = 0) out uvec4 r;
uint failed = 0u;
uint count = 0u;
void check(bool ok) {
    if (!ok) failed |= 1u << (count & 31u);
    count++;
}
bool near(float a, float b) { return abs(a - b) <= 1e-4 * max(1.0, abs(b)); }
void done() { r = uvec4(failed, count, 0u, 0u); }
