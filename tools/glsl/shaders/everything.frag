#version 300 es
precision highp float; precision highp int; precision highp sampler2DArray;
layout(std140) uniform B { mat3 m; layout(row_major) mat2x3 r; bool b[2]; int n; } inst[2];
uniform sampler2D tex[2]; uniform sampler2DArray arr; uniform highp sampler2DShadow sh;
in vec2 uv; flat in int id; layout(location=0) out vec4 c; layout(location=1) out uvec2 d;
const float tab[3] = float[](1.0, 2.0, sqrt(9.0));
int pick(int x) { switch (x) { case 0: return 3; case 1: x += 2; case 2: x *= 3; break; default: x = -x; } return x; }
vec4 look(sampler2D s, vec2 p) { return texture(s, p) * textureLod(s, p, 1.0).yxzw; }
void main() {
  vec3 t = inst[1].m * vec3(uv, 1.0) + inst[0].r * uv;
  if (inst[0].b[id & 1]) { discard; }
  int w = pick(id); do { w--; if (w == 3) continue; t.x += tab[w % 3]; } while (w > 0);
  c = look(tex[1], t.xy) + texture(arr, t) + vec4(texture(sh, t)) + texelFetch(tex[0], ivec2(id), 0) + vec4(textureSize(arr, 0), 1);
  c.zyx[id] += gl_FragCoord.x + (gl_FrontFacing ? 1.0 : 0.0) + gl_PointCoord.y;
  mat4 k = mat4(2.0); k[id][1] = 3.0; c = k * c; float ip; c.x = modf(c.x, ip); c.y += ip;
  d = uvec2(uint(id) << 2, 7u); d.x ^= 5u; vec4[2] q = vec4[2](c, c); c = q[id];
}
