attribute vec4 pos; attribute vec2 uv; uniform mat4 mvp; uniform vec2 scale[3];
varying vec2 v; varying float k;
struct L { vec3 dir; float power; };
uniform L lights[2];
float f(in vec3 a, out float b) { b = a.x; return dot(a, vec3(0.5)); }
void main() {
    float q; float s = 0.0;
    for (int i = 0; i < 2; i++) { s += f(lights[i].dir, q) * lights[i].power + q; if (s > 4.0) break; }
    gl_Position = mvp * pos * vec4(scale[1], 1.0, 1.0);
    v = uv.yx; k = s > 1.0 && uv.x < 0.5 ? s : 2.0 * s; gl_Position.xy += v;
}
