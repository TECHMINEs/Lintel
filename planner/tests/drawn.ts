import { type Line } from '../engine/find.ts';
import { furniture, measures } from '../engine/draw.ts';
import { type Point, add, area, dot, far, less, meet, onLine, times, turn, unit } from '../engine/geometry.ts';
import { rim } from '../engine/outline.ts';
import { type Plan, ends, placeOf, spaces, wallOf } from '../engine/plan.ts';

/* Turns a plan into the bare lines that a CAD program would print, so that the finder of walls can be tried on plans whose truth is known. */
export interface Style { filled?: boolean; pens?: boolean; frame?: boolean; furnished?: boolean; measured?: boolean; tilt?: number }
export function drawn(p: Plan, s: Style = {}): Line[] {
  const out: Line[] = [], pen = (w: number) => (s.pens === false ? 0.25 : w), line = (a: Point, b: Point, w = 0.25) => { if (far(a, b) > 1) out.push({ points: [a, b], dark: 1, pen: pen(w) }); };
  const cut = (a: Point, b: Point, mine: (o: Plan['openings'][number], mid: Point) => boolean) => { const d = unit(less(b, a)), l = far(a, b), gaps = p.openings.filter((o) => mine(o, placeOf(p, o)!.mid)).map((o) => { const q = placeOf(p, o)!, u = dot(less(q.from, a), d), v = dot(less(q.to, a), d); return [Math.max(0, Math.min(u, v)), Math.min(l, Math.max(u, v))]; }).filter(([u, v]) => v > u + 1).sort((x, y) => x[0] - y[0]); let at = 0; for (const [u, v] of gaps) { if (u > at) line(add(a, times(d, at)), add(a, times(d, u)), 0.7); at = Math.max(at, v); } if (l > at) line(add(a, times(d, at)), b, 0.7); };
  if (s.filled) for (const w of p.walls) { if (w.kind === 'none') continue; const [a, b] = ends(p, w), d = unit(less(b, a)), n = times(turn(d), w.thick / 2); let at = -w.thick / 2; const put = (u: number, v: number) => { if (v - u < 1) return; const x = add(a, times(d, u)), y = add(a, times(d, v)); out.push({ points: [add(x, n), add(y, n), less(y, n), less(x, n), add(x, n)], fill: true, dark: 1, pen: 0 }); }; for (const o of p.openings.filter((x) => x.wall === w.id).sort((x, y) => x.at - y.at)) { put(at, o.at - o.w / 2); at = o.at + o.w / 2; } put(at, far(a, b) + w.thick / 2); }
  else {
    for (const q of spaces(p)) q.clear.forEach((a, i) => { const b = q.clear[(i + 1) % q.clear.length], m = { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }, w = q.walls.map((v) => ({ v, l: onLine(m, v.from, v.to) })).sort((x, y) => x.l.away - y.l.away)[0].v, along = q.walls.filter((v) => onLine(v.from, w.from, w.to).away < 1 || onLine(between(v.from, v.to), a, b).away < 130); if (wallOf(p, w.id)?.kind === 'none') return; cut(a, b, (o) => along.some((v) => v.id === o.wall)); });
    const r = rim(p); if (r) { const ring = area(r) > 0 ? r : [...r].reverse(), half = (q: Point, e: Point) => { const m = between(q, e); return (p.walls.filter((w) => onLine(m, ...ends(p, w)).away < 2)[0]?.thick ?? p.walls.map((w) => ({ w, l: onLine(m, ...ends(p, w)) })).sort((u, v) => u.l.away - v.l.away)[0].w.thick) / 2; }, T = 115, o = ring.map((q, i) => { const a = ring[(i + ring.length - 1) % ring.length], b = ring[(i + 1) % ring.length], d = unit(less(q, a)), e = unit(less(b, q)); return meet(less(q, times(turn(d), half(a, q))), d, less(q, times(turn(e), half(q, b))), e) ?? q; }); o.forEach((a, i) => { const b = o[(i + 1) % o.length]; cut(a, b, (_, mid) => onLine(mid, a, b).away < T + 15 && onLine(mid, a, b).t > 0 && onLine(mid, a, b).t < 1); }); }
  }
  for (const o of p.openings) {
    const q = placeOf(p, o)!, d = unit(less(q.to, q.from)), n = times(turn(q.along), q.thick / 2); if (!s.filled) for (const u of [q.from, q.to]) line(add(u, n), less(u, n)); if (o.kind === 'gap') continue;
    if (o.kind === 'window') for (const v of [-1, -0.15, 0.15, 1]) line(add(q.from, times(n, v)), add(q.to, times(n, v)), 0.18);
    else if (o.kind === 'slide') { line(add(q.from, times(n, 0.3)), add(add(q.from, times(d, o.w * 0.55)), times(n, 0.3)), 0.35); line(less(q.to, times(n, 0.3)), less(less(q.to, times(d, o.w * 0.55)), times(n, 0.3)), 0.35); }
    else { const leaf = (h: Point, way: Point, w: number) => { const f = add(h, times(q.into, q.thick / 2)), tip = add(f, times(q.into, w)); out.push({ points: [f, add(f, times(way, 40)), add(tip, times(way, 40)), tip, f], dark: 1, pen: pen(0.25) }, { points: Array.from({ length: 9 }, (_, k) => add(add(f, times(way, w * Math.sin((k * Math.PI) / 16))), times(q.into, w * Math.cos((k * Math.PI) / 16)))), curve: true, dark: 1, pen: pen(0.18) }); }; if (o.kind === 'double') { leaf(q.from, d, o.w / 2); leaf(q.to, times(d, -1), o.w / 2); } else leaf(q.from, d, o.w); }
  }
  if (s.furnished !== false) for (const m of furniture(p)) if (m.t !== 'text') out.push({ points: m.points, dark: 1, pen: pen(0.18), curve: m.points.length > 9 });
  if (s.measured !== false) for (const m of measures(p, 'ft')) if (m.t === 'line') out.push({ points: m.points, dark: 1, pen: pen(0.13) });
  if (s.frame) { const x = p.corners.map((c) => c.x), y = p.corners.map((c) => c.y), a = Math.min(...x) - 5200, b = Math.max(...x) + 9000, c = Math.min(...y) - 4300, d = Math.max(...y) + 3000; for (const e of [0, 210]) { const q = [{ x: a + e, y: c + e }, { x: b - e, y: c + e }, { x: b - e, y: d - e }, { x: a + e, y: d - e }]; q.forEach((u, i) => line(u, q[(i + 1) % 4], e ? 0.25 : 1)); } for (const e of [0, 900, 1800]) line({ x: b - 6200, y: d - 210 - e }, { x: b - 210, y: d - 210 - e }); line({ x: b - 6200, y: d - 210 }, { x: b - 6200, y: d - 2010 }); }
  if (s.tilt) { const t = (s.tilt * Math.PI) / 180, c = Math.cos(t), z = Math.sin(t); for (const l of out) l.points = l.points.map((q) => ({ x: q.x * c - q.y * z, y: q.x * z + q.y * c })); } return out;
}
const between = (a: Point, b: Point): Point => ({ x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 });

/** How much of the truth was found, how much of what was found is true, and what became of the openings. In shares of one. */
export function compare(p: Plan, truth: Plan, tilt = 0): { found: number; right: number; exact: number; there: number; openings: number; wrong: number; rooms: [number, number] } {
  const t = (tilt * Math.PI) / 180, c = Math.cos(t), z = Math.sin(t), turned = (q: Point): Point => ({ x: q.x * c - q.y * z, y: q.x * z + q.y * c }), T = truth.walls.filter((w) => w.kind !== 'none').map((w) => ends(truth, w).map(turned)), F = p.walls.map((w) => ends(p, w) as Point[]);
  const cover = (a: Point[][], b: Point[][]) => { let all = 0, hit = 0; for (const [u, v] of a) { const n = Math.max(2, Math.round(far(u, v) / 60)), l = far(u, v) / n; for (let i = 0; i < n; i++) { const q = add(u, times(less(v, u), (i + 0.5) / n)); all += l; if (b.some(([x, y]) => onLine(q, x, y).away < 70)) hit += l; } } return all ? hit / all : 0; };
  const spots = (x: Plan, f: (q: Point) => Point) => x.openings.map((o) => ({ k: o.kind, w: o.w, q: f(placeOf(x, o)!.mid) })), A = spots(truth, turned), B = spots(p, (q) => q), near = A.filter((a) => B.some((b) => far(a.q, b.q) < 220)).length;
  return { found: cover(T, F), right: cover(F, T), exact: A.filter((a) => B.some((b) => far(a.q, b.q) < 220 && a.k === b.k && Math.abs(a.w - b.w) < 120)).length, there: near, openings: A.length, wrong: B.filter((b) => !A.some((a) => far(a.q, b.q) < 220)).length, rooms: [spaces(p).length, spaces(truth).length] };
}
