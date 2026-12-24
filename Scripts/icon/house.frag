#version 300 es
// The icon of Storey: a house of two storeys, cut open from top to bottom. The cut is an S. Its lamps are lit.
precision highp float; precision highp int; precision highp sampler2D;
uniform sampler2D uPrev; uniform vec2 uRes; uniform int uFrame;
uniform vec3 uCam, uAt; uniform float uFov, uSky, uLamp, uDepth, uThick, uPlain;
uniform vec3 uWall, uFloor, uBody;
out vec4 o; const float PI = 3.14159265;
uint st; float rnd() { st = st * 747796405u + 2891336453u; uint w = ((st >> ((st >> 28u) + 4u)) ^ st) * 277803737u; w = (w >> 22u) ^ w; return float(w) / 4294967296.0; }
float box(vec3 p, vec3 b, float r) { vec3 q = abs(p) - b + r; return length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.) - r; }
float box2(vec2 p, vec2 b, float r) { vec2 q = abs(p) - b + r; return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - r; }

// The house: half its width, where it stands, and how high it is. The floor between the storeys lies in the middle.
const float A = .455, FL = -.56, TOP = .60, MID = .02; const float R = .046;
vec3 lampAt(int i) { return i == 0 ? vec3(.155, TOP - uThick - .140, uDepth * .52) : vec3(-.030, MID - uThick * .5 - .140, uDepth * .52); }
bool dark = false;
float house(vec3 p) {
  float t = uThick, h = t * .5; vec2 q = p.xy;
  float d = box2(q - vec2(0, TOP - h), vec2(A, h), .0); d = min(d, box2(q - vec2(0, MID), vec2(A, h), .0)); d = min(d, box2(q - vec2(0, FL + h), vec2(A, h), .0));
  d = min(d, box2(q - vec2(-A + h, (TOP + MID) * .5), vec2(h, (TOP - MID) * .5), .0)); d = min(d, box2(q - vec2(A - h, (FL + MID) * .5), vec2(h, (MID - FL) * .5), .0));
  vec2 w = vec2(d + .007, p.z - uDepth + .007); return min(max(w.x, w.y), 0.) + length(max(w, 0.)) - .007;
}
float cords(vec3 p) { float d = 9.; for (int i = 0; i < 2; i++) { vec3 l = lampAt(i), q = p - l; float up = .140; d = min(d, max(length(q.xz) - .0042, abs(q.y - up * .5) - up * .5)); d = min(d, max(length(q.xz) - .017, abs(q.y - R - .004) - .012)); } return d; }
// What stands in the rooms, at the size it has in a house: a bed upstairs, and a table with two chairs downstairs. 7 timber, 8 linen, 9 blanket
vec2 furniture(vec3 p) {
  vec2 m = vec2(9., 7.); if (uPlain > .5) return m; float zc = uDepth * .52, a;
  vec3 b = p - vec3(-A + uThick + .205, MID + uThick * .5, zc);
  if (abs(b.x) < .3 && b.y > -.05 && b.y < .3) {
    a = box(b - vec3(0, .036, 0), vec3(.182, .017, .102), .004); a = min(a, box(b - vec3(-.180, .085, 0), vec3(.010, .085, .106), .006)); a = min(a, box(b - vec3(.160, .012, 0), vec3(.012, .012, .090), .002)); a = min(a, box(b - vec3(-.150, .012, 0), vec3(.012, .012, .090), .002)); if (a < m.x) m = vec2(a, 7.);
    a = box(b - vec3(.006, .066, 0), vec3(.170, .020, .096), .014); vec3 l = b - vec3(-.122, .096, 0.); l.z = abs(l.z) - .046; a = min(a, box(l, vec3(.034, .015, .038), .014)); if (a < m.x) m = vec2(a, 8.);
    a = box(b - vec3(.072, .066, 0), vec3(.107, .025, .101), .014); if (a < m.x) m = vec2(a, 9.);
  }
  b = p - vec3(-.030, FL + uThick, zc);
  if (abs(b.x) < .34 && b.y > -.05 && b.y < .3) {
    a = box(b - vec3(0, .124, 0), vec3(.128, .007, .076), .003); vec3 l = vec3(abs(b.x) - .106, b.y - .060, abs(b.z) - .056); a = min(a, box(l, vec3(.0065, .060, .0065), .002));
    vec3 c = vec3(abs(b.x) - .175, b.y, b.z); a = min(a, box(c - vec3(0, .072, 0), vec3(.040, .006, .040), .003)); a = min(a, box(vec3(abs(c.x) - .034, c.y - .036, abs(c.z) - .034), vec3(.005, .036, .005), .0015)); a = min(a, box(c - vec3(.036, .118, 0), vec3(.005, .046, .040), .003)); if (a < m.x) m = vec2(a, 7.);
  } return m;
}
// 1 wall, 2 floor, 3 house, 5 brass, 6 lamp
vec2 map(vec3 p) {
  vec2 m = vec2(p.z, 1.); float a = p.y - FL; if (a < m.x) m = vec2(a, 2.); a = house(p); if (a < m.x) m = vec2(a, 3.);
  a = cords(p); if (a < m.x) m = vec2(a, 5.); vec2 f = furniture(p); if (f.x < m.x) m = f;
  if (!dark) { a = min(length(p - lampAt(0)), length(p - lampAt(1))) - R; if (a < m.x) m = vec2(a, 6.); } return m;
}
bool trace(vec3 ro, vec3 rd, float far, out float t, out vec3 n, out int id) { t = 1e-3; for (int k = 0; k < 170; k++) { vec3 p = ro + rd * t; vec2 m = map(p); if (m.x < 2.5e-4) { const vec2 e = vec2(7e-4, 0); n = normalize(vec3(map(p + e.xyy).x - map(p - e.xyy).x, map(p + e.yxy).x - map(p - e.yxy).x, map(p + e.yyx).x - map(p - e.yyx).x)); id = int(m.y + .5); return true; } t += max(m.x * .95, 2e-4); if (t > far) return false; } return false; }
bool clear_(vec3 ro, vec3 to) { vec3 d = to - ro; float L = length(d); d /= L; float t = 2e-3; dark = true; bool ok = true; for (int k = 0; k < 90; k++) { float m = map(ro + d * t).x; if (m < 2e-4) { ok = false; break; } t += max(m * .95, 4e-4); if (t > L - 2e-3) break; } dark = false; return ok; }
vec3 cosDir(vec3 n) { float a = 2. * PI * rnd(), z = 2. * rnd() - 1., r = sqrt(max(0., 1. - z * z)); return normalize(n + vec3(r * cos(a), r * sin(a), z) * .9995); }
vec3 ggx(vec3 n, float r) { float a = r * r, u = rnd(), v = rnd(), c = sqrt((1. - u) / (1. + (a * a - 1.) * u)), s = sqrt(1. - c * c), f = 2. * PI * v; vec3 t = normalize(abs(n.y) < .9 ? cross(n, vec3(0, 1, 0)) : cross(n, vec3(1, 0, 0))), b = cross(n, t); return normalize(t * s * cos(f) + b * s * sin(f) + n * c); }
float sbox(vec3 d, vec3 c, vec2 h, float s) { c = normalize(c); vec3 r = normalize(cross(vec3(0, 1, 0), c)), up = cross(c, r); float k = dot(d, c); if (k <= 0.) return 0.; vec2 q = vec2(dot(d, r), dot(d, up)) / k, e = smoothstep(h + s, h - s, abs(q)); return e.x * e.y; }
vec3 room(vec3 d) { return uSky * (vec3(.20, .19, .20) + vec3(2.6, 2.45, 2.35) * sbox(d, vec3(-.75, .85, .75), vec2(.75, .55), .25) + vec3(.55, .50, .62) * sbox(d, vec3(1.2, .2, .6), vec2(.35, 1.), .3)); }
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p) { float s = 0., a = .5; for (int i = 0; i < 4; i++) { s += a * vn(p); p = p * 2.03 + 17.1; a *= .5; } return s; }
vec3 teak(vec2 g, float seed) {
  g += seed * vec2(3.7, 1.9); float w = fbm(vec2(g.x * 3.2, g.y * .75)) - .5, big = fbm(vec2(g.x * 1.1, g.y * .42) + 9.) - .5, r = g.x * 17. + w * 5.5 + big * 11.; float x = fract(r), ring = smoothstep(.0, .72, x) * smoothstep(1., .90, x);
  float fine = vn(vec2(g.x * 210., g.y * 3.5)), pore = smoothstep(.70, .92, vn(vec2(g.x * 340., g.y * 9.) + 40.)) * (.35 + .65 * ring), tone = fbm(vec2(g.x * 1.7, g.y * .3) + 3.);
  vec3 c = mix(vec3(.330, .118, .032), vec3(.600, .262, .082), clamp(tone * 1.3 - .12, 0., 1.)); c = mix(c, c * vec3(.40, .33, .28), ring * .80); c *= .86 + .28 * fine; c *= 1. - .40 * pore; return c;
}

const vec3 WARM = vec3(1., .62, .27);
vec3 bodyColour(vec3 p, vec3 n) {
  float t = uThick; bool onTop = n.y > .7 && (abs(p.y - (FL + t)) < .01 || abs(p.y - (MID + t * .5)) < .01);
  if (onTop && uPlain < .5) { float s = floor(p.z / .062); vec3 c = teak(vec2(p.z * 1.3, p.x * .8), 3. + s * 1.7) * 1.25; return c * (.8 + .2 * smoothstep(.0, .06, abs(fract(p.z / .062) - .5) * 2. < .97 ? 1. : 0.)); }
  return uBody * (.97 + .05 * vn(p.xy * 90. + p.z * 60.));
}
vec3 shade(vec3 ro, vec3 rd) {
  vec3 col = vec3(0), thr = vec3(1); bool spec = true;
  for (int k = 0; k < 7; k++) {
    float t; vec3 n; int id; if (!trace(ro, rd, 30., t, n, id)) { col += thr * (k > 0 ? room(rd) : vec3(.02)); break; }
    vec3 p = ro + rd * t, alb; float rough, coat;
    if (id == 6) { if (spec) col += thr * (k == 0 ? mix(vec3(1.9, 1.35, .74), vec3(5., 4.4, 3.4), pow(max(dot(-rd, n), 0.), 1.1)) : WARM * uLamp * .35); break; }
    if (id == 1) { alb = uWall; rough = .45; coat = .03; } else if (id == 2) { alb = uFloor; rough = .15; coat = .05; } else if (id == 3) { alb = bodyColour(p, n); rough = .38; coat = .04; }
    else if (id == 7) { alb = teak(p.xy * 1.6 + p.z, 5.) * .95; rough = .32; coat = .045; } else if (id == 8) { alb = vec3(.86, .82, .74); rough = .6; coat = .02; } else if (id == 9) { alb = vec3(.56, .105, .045); rough = .6; coat = .02; }
    else { thr *= vec3(1., .72, .36); vec3 r = reflect(rd, ggx(n, .18)); if (dot(r, n) <= 0.) break; ro = p + n * 1e-3; rd = r; spec = true; continue; }
    float F = coat + (1. - coat) * pow(1. - max(dot(-rd, n), 0.), 5.); if (id != 2) F = min(F, .35); if (rnd() < F) { vec3 r = reflect(rd, ggx(n, rough)); if (dot(r, n) <= 0.) break; ro = p + n * 1e-3; rd = r; spec = true; continue; }
    thr *= alb; ro = p + n * 1.2e-3;
    // straight to a point of one of the lamps, so that the picture settles quickly
    vec3 c = lampAt(rnd() < .5 ? 0 : 1); float z = 2. * rnd() - 1., a = 2. * PI * rnd(), s = sqrt(1. - z * z); vec3 nl = vec3(s * cos(a), s * sin(a), z), q = c + nl * R, l = q - ro; float d2 = dot(l, l); l /= sqrt(d2); float cn = dot(n, l), cl = dot(-l, nl);
    if (cn > 0. && cl > 0. && clear_(ro, q)) col += thr * WARM * uLamp * cn * cl / d2 * 4. * PI * R * R * 2. / PI;
    if (k > 1) { float pr = clamp(max(thr.r, max(thr.g, thr.b)) * 1.6, .08, 1.); if (rnd() > pr) break; thr /= pr; }
    rd = cosDir(n); spec = false;
  } return min(col, vec3(14.));
}
void main() {
  st = uint(gl_FragCoord.x) * 1973u + uint(gl_FragCoord.y) * 9277u + uint(uFrame) * 26699u + 1u; st = st * 747796405u + 2891336453u; rnd(); rnd();
  vec3 f = normalize(uAt - uCam), r = normalize(cross(f, vec3(0, 1, 0))), u = cross(r, f); vec4 acc = vec4(0);
  for (int s = 0; s < 2; s++) { vec2 j = vec2(rnd() + rnd() - 1., rnd() + rnd() - 1.) * .7 + .5, q = ((floor(gl_FragCoord.xy) + j) * 2. - uRes) / uRes.x * uFov; acc += vec4(shade(uCam, normalize(f + r * q.x + u * q.y)), 1.); }
  vec4 pv = texelFetch(uPrev, ivec2(gl_FragCoord.xy), 0); o = uFrame == 0 ? acc : pv + acc;
}
