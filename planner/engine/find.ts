import { type Point, add, boxOf, dot, far, less, onLine, times, turn, unit } from './geometry.ts';
import { type Opening, type OpeningKind, type Plan, cornerAt, emptyPlan, ends, newID, settled, spaces } from './plan.ts';
import { ROOMS } from './rooms.ts';
import { usual } from './edit.ts';
import type { Unit } from './units.ts';
import { inside } from './geometry.ts';

/*
 * Finds walls, doors and windows in the lines of a drawing, by plain rules of geometry: two parallel lines as far apart as a wall is thick, a gap with a
 * quarter circle beside it, a gap with thin lines in it. Each find says how sure it is. Nothing of it counts until a person has taken it over.
 * All lengths are millimetres of the building.
 */
export interface Line { points: Point[]; fill?: boolean; dark?: number; curve?: boolean; /** How thick the pen was. */ pen?: number }
export interface FoundWall { a: Point; b: Point; thick: number; sure: number }
export interface FoundOpening { kind: OpeningKind; wall: number; at: number; w: number; sure: number; /** The middle of the swing, on the side to which the door opens. */ side?: Point; hinge?: Point }
export interface Found { walls: FoundWall[]; openings: FoundOpening[] }
interface Band { at: number; from: number; to: number; thick: number; sure: number; pen: number }
interface Run { at: number; from: number; to: number; dark: number; pen: number }

/** `slack` is how far two pieces of one line may lie beside each other: little in a CAD drawing, two dots or so in a scan. */
export function findWalls(lines: Line[], slack = 6, min = 60, max = 420): Found {
  const segs: { a: Point; b: Point; dark: number; pen: number }[] = [], arcs: { mid: Point; r: number; from: Point; to: Point }[] = [], blocks: { points: Point[]; dark: number }[] = [];
  for (const l of lines) {
    if (l.curve) { const c = quarter(l.points); if (c) arcs.push(c); if (l.points.length > 40) continue; }
    if (l.fill && (l.dark ?? 0) > 0.35) blocks.push({ points: l.points, dark: l.dark ?? 1 });
    const v = straight(l.points); for (let i = 1; i < v.length; i++) if (far(v[i - 1], v[i]) >= 25) segs.push({ a: v[i - 1], b: v[i], dark: l.dark ?? 1, pen: l.pen ?? 0 });
  }
  unframe(segs); unmeasure(segs);
  // The directions that the building has: the two that carry most of the length, at right angles or not.
  const way = new Map<number, number>(); for (const s of segs) { const t = Math.round((((Math.atan2(s.b.y - s.a.y, s.b.x - s.a.x) * 180) / Math.PI + 180) % 180) * 2) / 2 % 180, l = far(s.a, s.b); if (l > 250) way.set(t, (way.get(t) ?? 0) + l); }
  const total = [...way.values()].reduce((t, x) => t + x, 0), main = [...way].sort((a, b) => b[1] - a[1]).filter(([, l]) => l > total * 0.04), angles: number[] = []; for (const [t] of main) if (!angles.some((x) => Math.min(Math.abs(x - t), 180 - Math.abs(x - t)) < 4) && angles.length < 6) angles.push(t);
  const walls: FoundWall[] = [], openings: FoundOpening[] = [];
  const each = angles.map((t) => {
    const d = { x: Math.cos((t * Math.PI) / 180), y: Math.sin((t * Math.PI) / 180) }, n = turn(d), runs: Run[] = [];
    for (const s of segs) { const l = far(s.a, s.b), u = unit(less(s.b, s.a)); if (Math.abs(dot(u, n)) > 0.02 || Math.abs(dot(less(s.b, s.a), n)) > 25) continue; const p = dot(s.a, d), q = dot(s.b, d); runs.push({ at: (dot(s.a, n) + dot(s.b, n)) / 2, from: Math.min(p, q), to: Math.max(p, q), dark: s.dark, pen: s.pen }); void l; }
    const rows = joined(runs, slack), bands = pairs(rows, min, max);
    for (const b of blocks) for (const x of slabs(b.points, d, n, min, max)) if (!bands.some((y) => Math.abs(y.at - x.at) < 30 && y.from < x.to && x.from < y.to && Math.min(y.to, x.to) - Math.max(y.from, x.from) > (x.to - x.from) * 0.7)) bands.push({ ...x, sure: 0.9, pen: 0 }); else for (const y of bands) if (Math.abs(y.at - x.at) < 30 && y.from < x.to && x.from < y.to) y.sure = Math.max(y.sure, 0.92);
    return { d, n, rows, bands };
  });
  // A building has two or three thicknesses of wall. What stands in the rooms has any.
  // Where walls are filled, they all are, and a pair of thin lines is a window or a cupboard.
  const solid = each.flatMap((x) => x.bands).filter((b) => b.sure >= 0.9), full = solid.reduce((s, b) => s + b.to - b.from, 0) > 8000; if (full) for (const x of each) x.bands = x.bands.filter((b) => b.sure >= 0.9);
  const usual = thicknesses(each.flatMap((x) => x.bands)), like = (b: Band) => usual.list.some((u) => Math.abs(u - b.thick) <= 14), pens = each.flatMap((x) => x.bands).filter((b) => like(b) && b.pen > 0), pen = pens.length ? middleBy(pens.map((b) => [b.pen, b.to - b.from])) : 0;
  for (const { d, n, rows, bands: all } of each) {
    const good = all.filter((b) => (b.sure >= 0.9 && !usual.crowd) || (like(b) && (b.sure >= 0.9 || !pen || b.pen >= pen * 0.62))), bands = alone(good);
    // Pieces in one line become one wall, with an opening in each gap that looks like one.
    const lineUp = bands.sort((a, b) => a.at - b.at || a.from - b.from), used = new Set<Band>();
    for (const first of lineUp) {
      if (used.has(first)) continue; const row = lineUp.filter((b) => !used.has(b) && Math.abs(b.at - first.at) < 45 && Math.abs(b.thick - first.thick) < 60).sort((a, b) => a.from - b.from); let now: Band[] = [];
      const finish = () => { if (!now.length) return; const thick = middle(now.map((b) => b.thick)), at = weigh(now), twice = (end: number, way: 1 | -1) => { const one = swing(end, way, at, thick); return one === null ? null : swing(one, way, at, thick) ?? one; }, ends0 = twice(now[0].from, -1), ends1 = twice(Math.max(...now.map((b) => b.to)), 1), from = ends0 ?? now[0].from, to = ends1 ?? Math.max(...now.map((b) => b.to)), sure = now.reduce((s, b) => s + b.sure * (b.to - b.from), 0) / now.reduce((s, b) => s + b.to - b.from, 0), point = (u: number): Point => add(times(d, u), times(n, at)), i = walls.length; walls.push({ a: point(from), b: point(to), thick, sure });
        for (let k = 1; k < now.length; k++) { const g0 = Math.max(...now.slice(0, k).map((b) => b.to)), g1 = now[k].from, w = g1 - g0; if (w < 300) continue; const o = gap(g0, g1, at, thick); if (o) openings.push({ kind: o.kind, sure: o.sure, side: o.side, hinge: o.hinge, wall: i, at: (o.between ? (o.between[0] + o.between[1]) / 2 : (g0 + g1) / 2) - from, w: o.between ? o.between[1] - o.between[0] : w }); }
        // A door right in the corner has no wall on its other side.
        for (const [u, v] of [[ends0, now[0].from], [ends1, Math.max(...now.map((b) => b.to))]]) if (u !== null) { const o = gap(Math.min(u!, v!), Math.max(u!, v!), at, thick); if (o) openings.push({ kind: o.kind, sure: o.sure, side: o.side, hinge: o.hinge, wall: i, at: (o.between ? (o.between[0] + o.between[1]) / 2 : (u! + v!) / 2) - from, w: o.between ? o.between[1] - o.between[0] : Math.abs(u! - v!) }); }
        // A window whose outer lines run on in line with the wall shows itself by the glass inside.
        const glass = rows.filter((r) => Math.abs(r.at - at) < thick / 2 - 8 && r.to - r.from >= 380 && r.to - r.from <= 6000 && r.from > from - 20 && r.to < to + 20).sort((a, b) => a.from - b.from), seen: { from: number; to: number; n: number; parts: Run[] }[] = []; for (const g of glass) { const s = seen.find((x) => g.from < x.to - 20 && g.to > x.from + 20); if (s) { s.from = Math.min(s.from, g.from); s.to = Math.max(s.to, g.to); s.n++; s.parts.push(g); } else seen.push({ from: g.from, to: g.to, n: 1, parts: [g] }); }
        for (const s of seen) { const w = s.to - s.from, mid = (s.from + s.to) / 2 - from; if (openings.some((o) => o.wall === i && Math.abs(o.at - mid) < (o.w + w) / 2 - 30)) continue; const past = s.parts.length >= 2 && s.parts.every((g) => g.to - g.from < w * 0.8) && w >= 900; openings.push({ kind: past ? 'slide' : 'window', wall: i, at: mid, w, sure: s.n >= 2 ? 0.8 : 0.6 }); }
        now = []; };
      /** Where a door swings at the end of a wall, the wall goes on behind it. */
      const swing = (end: number, way: 1 | -1, at: number, thick: number): number | null => { for (const a of arcs) for (const [p, q] of [[a.mid, a.from], [a.mid, a.to]]) { const u = dot(p, d), v = dot(q, d); if (Math.abs(dot(p, n) - at) > thick / 2 + 45 || Math.abs(dot(q, n) - at) > thick / 2 + 45) continue; const [near, away] = Math.abs(u - end) < Math.abs(v - end) ? [u, v] : [v, u]; if (Math.abs(near - end) < 70 && (away - end) * way > 300) return away; } return null; };
      const gap = (g0: number, g1: number, at: number, thick: number): (Omit<FoundOpening, 'wall' | 'at' | 'w'> & { between?: [number, number] }) | null => {
        const w = g1 - g0, left = add(times(d, g0), times(n, at)), right = add(times(d, g1), times(n, at)), near = arcs.filter((a) => a.r > w * 0.4 && a.r < w * 1.25 && (far(a.mid, left) < thick + w * 0.16 || far(a.mid, right) < thick + w * 0.16));
        if (near.length) { const a = near[0], two = near.length > 1 && far(near[0].mid, near[1].mid) > w * 0.6 && near[0].r < w * 0.75, side = [a.from, a.to].sort((x, y) => Math.abs(dot(y, n) - at) - Math.abs(dot(x, n) - at))[0]; const shut = [a.from, a.to].sort((x, y) => Math.abs(dot(x, n) - at) - Math.abs(dot(y, n) - at))[0], edge = [dot(a.mid, d), dot(shut, d)].sort((x, y) => x - y) as [number, number]; return { kind: two ? 'double' : 'door', sure: 0.9, side, hinge: far(a.mid, left) < far(a.mid, right) ? left : right, ...(!two && edge[1] - edge[0] > 300 && edge[0] > g0 - 60 && edge[1] < g1 + 60 ? { between: edge } : {}) }; }
        const inside = rows.filter((r) => Math.abs(r.at - at) < thick / 2 + 12 && r.from < g0 + w * 0.2 && r.to > g1 - w * 0.2).length; if (inside >= 2 && w >= 400) return { kind: 'window', sure: inside >= 3 ? 0.85 : 0.65 };
        // Two leaves that pass each other.
        const leaves = rows.filter((r) => Math.abs(r.at - at) < thick / 2 + 20 && r.from > g0 - 30 && r.to < g1 + 30 && r.to - r.from > w * 0.35 && r.to - r.from < w * 0.8); if (w >= 900 && leaves.some((r) => r.from < g0 + w * 0.1) && leaves.some((r) => r.to > g1 - w * 0.1)) return { kind: 'slide', sure: 0.8 };
        return w <= 2600 ? { kind: 'gap', sure: 0.4 } : null;
      };
      for (const b of row) { if (now.length) { const end = Math.max(...now.map((x) => x.to)), w = b.from - end; if (w > 60 && !gap(end, b.from, first.at, first.thick)) finish(); } now.push(b); used.add(b); } finish();
    }
  }
  // Railings and other thin walls close a floor between walls that are sure.
  const touch = (p: Point) => walls.some((w) => { const d = unit(less(w.b, w.a)), t = dot(less(p, w.a), d); return Math.abs(dot(less(p, w.a), turn(d))) < w.thick / 2 + 90 && t > -260 && t < far(w.a, w.b) + 260; });
  for (let round = 0; round < 2; round++) for (const { d, n, bands } of each) for (const b of bands) {
    if (b.to - b.from < 800 || b.thick > 260 || (pen > 0 && b.pen < pen * 0.62)) continue; const at = (u: number): Point => add(times(d, u), times(n, b.at)), ends1 = [at(b.from), at(b.to)]; if (walls.some((w) => { const e = unit(less(w.b, w.a)); if (Math.abs(dot(e, n)) > 0.05) return false; const m = less(at((b.from + b.to) / 2), w.a), t = dot(m, e); return Math.abs(dot(m, turn(e))) < (w.thick + b.thick) / 2 + 60 && t > -50 && t < far(w.a, w.b) + 50; })) continue;
    // Its other end may be the corner where it meets another railing.
    const other = (p: Point) => each.some((x) => Math.abs(dot(x.d, d)) < 0.1 && x.bands.some((y) => y.to - y.from > 800 && Math.abs(y.thick - b.thick) < 15 && [y.from, y.to].some((u) => far(add(times(x.d, u), times(x.n, y.at)), p) < b.thick + 160))); const held = ends1.map(touch); if (held[0] && held[1] || (held[0] && other(ends1[1])) || (held[1] && other(ends1[0]))) walls.push({ a: ends1[0], b: ends1[1], thick: b.thick, sure: 0.6 });
  }
  // A scan has no quarter circles that could be read. A gap as wide as a door is taken for one, also at the end of a wall that stops short of the next.
  if (!arcs.length) {
    for (const o of openings) if (o.kind === 'gap' && o.w >= 550 && o.w <= 1350) { o.kind = 'door'; o.sure = 0.45; }
    for (const [i, w] of walls.entries()) for (const end of ['a', 'b'] as const) {
      const d = unit(less(w[end], w[end === 'a' ? 'b' : 'a'])), whole = far(w.a, w.b); if (whole < 700) continue; const foot = w[end === 'a' ? 'b' : 'a']; if (!walls.some((x) => { if (x === w || far(x.a, x.b) < 1800) return false; const e = unit(less(x.b, x.a)), t = dot(less(foot, x.a), e); return Math.abs(dot(e, d)) < 0.3 && Math.abs(dot(less(foot, x.a), turn(e))) < x.thick / 2 + 170 && t > -200 && t < far(x.a, x.b) + 200; })) continue; let best = Infinity;
      for (const x of walls) { if (x === w) continue; const e = unit(less(x.b, x.a)), k = d.x * e.y - d.y * e.x; if (Math.abs(k) < 0.9) continue; const v = less(x.a, w[end]), t = (v.x * e.y - v.y * e.x) / k, u = (v.x * d.y - v.y * d.x) / k; if (u < -150 || u > far(x.a, x.b) + 150 || t < -x.thick) continue; best = Math.min(best, Math.max(0, t - x.thick / 2) < 90 ? 0 : t); if (t > 500 && t < 1500 && best === t) best = t; }
      if (best < 500 || best > 1500) continue; const width = Math.min(best - 40, 1100); w[end] = add(w[end], times(d, best)); if (end === 'a') for (const o of openings) if (o.wall === i) o.at += best; openings.push({ kind: 'door', wall: i, at: end === 'a' ? best - width / 2 : whole + width / 2, w: width, sure: 0.4 });
    }
  }
  return connected(walls, openings);
}

/** Takes the frame of the sheet away: lines round everything, with empty paper between them and the drawing on two sides or more. */
function unframe(segs: { a: Point; b: Point }[]): void {
  if (segs.length < 12) return; const b = boxOf(segs.flatMap((s) => [s.a, s.b])), edge = (s: { a: Point; b: Point }): boolean => { const w = Math.abs(s.a.x - s.b.x), h = Math.abs(s.a.y - s.b.y), m = { x: (s.a.x + s.b.x) / 2, y: (s.a.y + s.b.y) / 2 }; return (w > b.w * 0.8 && h < 30 && Math.min(m.y - b.y, b.y + b.h - m.y) < b.h * 0.05) || (h > b.h * 0.8 && w < 30 && Math.min(m.x - b.x, b.x + b.w - m.x) < b.w * 0.05); };
  // Four lines that make the whole rectangle. The outside of a building with its measures doesn’t.
  const round = [0, 1, 2, 3].every((k) => segs.some((s) => { const lying = Math.abs(s.a.y - s.b.y) < 5, l = far(s.a, s.b); return k < 2 ? lying && l > b.w * 0.97 && Math.abs((k ? b.y + b.h : b.y) - s.a.y) < 8 : !lying && Math.abs(s.a.x - s.b.x) < 5 && l > b.h * 0.97 && Math.abs((k === 3 ? b.x + b.w : b.x) - s.a.x) < 8; })); if (!round) return;
  const rest = segs.filter((s) => !edge(s)); if (!rest.length || rest.length === segs.length) return; const c = boxOf(rest.flatMap((s) => [s.a, s.b])), empty = [c.x - b.x, c.y - b.y, b.x + b.w - c.x - c.w, b.y + b.h - c.y - c.h].filter((m) => m > 500).length;
  if (empty >= 2) { segs.length = 0; for (const s of rest) segs.push(s as never); unframe(segs); }
}
/** Takes lines of measure away. They carry a slanting stroke or an arrow at both ends. So do the sides of rounded furniture, which is no loss. */
function unmeasure(segs: { a: Point; b: Point }[]): void {
  /** A line across it that runs on over both its sides, as the thin lines do that a measure hangs between. */
  const across = segs.filter((s) => { const l = far(s.a, s.b); return l > 290 && l < 1000; }), hung = (p: Point, d: Point): boolean => across.some((s) => { const e = unit(less(s.b, s.a)); if (Math.abs(dot(e, d)) > 0.05) return false; const l = onLine(p, s.a, s.b); return l.away < 16 && far(p, s.a) > 45 && far(p, s.b) > 45; });
  const cell = 400, small = new Map<string, { a: Point; b: Point }[]>(), key = (p: Point) => `${Math.floor(p.x / cell)},${Math.floor(p.y / cell)}`; for (const s of segs) { const l = far(s.a, s.b); if (l > 340) continue; for (const k of new Set([key(s.a), key(s.b)])) small.set(k, [...(small.get(k) ?? []), s]); }
  const marked = (p: Point, d: Point): boolean => { for (let i = -1; i <= 1; i++) for (let j = -1; j <= 1; j++) for (const s of small.get(`${Math.floor(p.x / cell) + i},${Math.floor(p.y / cell) + j}`) ?? []) { const e = unit(less(s.b, s.a)), c = Math.abs(dot(e, d)); if (c < 0.99 && c > 0.14 && onLine(p, s.a, s.b).away < 12) return true; } return false; };
  const keep = segs.filter((s) => { if (far(s.a, s.b) < 300) return true; const d = unit(less(s.b, s.a)); return !((marked(s.a, d) && marked(s.b, d)) || (hung(s.a, d) && hung(s.b, d))); }); if (keep.length < segs.length) { segs.length = 0; for (const s of keep) segs.push(s as never); }
}
const middle = (a: number[]): number => [...a].sort((x, y) => x - y)[Math.floor(a.length / 2)], weigh = (b: Band[]): number => b.reduce((t, x) => t + x.at * (x.to - x.from), 0) / b.reduce((t, x) => t + x.to - x.from, 0);
/** Without the points in the middle of straight stretches. */
function straight(p: Point[]): Point[] { const out: Point[] = []; for (const q of p) { while (out.length > 1) { const a = out.at(-2)!, b = out.at(-1)!, u = unit(less(q, a)); if (Math.abs(dot(less(b, a), turn(u))) < 2 && dot(less(b, a), u) <= far(a, q)) out.pop(); else break; } out.push(q); } return out; }
/** Lines on top of each other or end to end become one. */
function joined(runs: Run[], slack: number): Run[] {
  const out: Run[] = [], groups: Run[][] = []; for (const r of [...runs].sort((a, b) => a.at - b.at)) { const g = groups.at(-1); if (g && r.at - g[0].at < slack) g.push(r); else groups.push([r]); }
  for (const g of groups) { g.sort((a, b) => a.from - b.from); let now: Run | null = null; for (const r of g) { if (now && r.from <= now.to + 8) { now.to = Math.max(now.to, r.to); now.dark = Math.max(now.dark, r.dark); now.pen = Math.max(now.pen, r.pen); } else { now = { ...r }; out.push(now); } } } return out;
}
/**
 * Two lines, as far from each other as a wall is thick. What lies between them parts them, unless both run on past it on either side, as the faces of a wall
 * do past the glass of a window.
 */
function pairs(rows: Run[], min: number, max: number): Band[] {
  const out: Band[] = [], by = [...rows].sort((a, b) => a.at - b.at);
  for (let i = 0; i < by.length; i++) for (let j = i + 1; j < by.length; j++) {
    const thick = by[j].at - by[i].at; if (thick > max) break; if (thick < min) continue; const from = Math.max(by[i].from, by[j].from), to = Math.min(by[i].to, by[j].to); if (to - from < 60) continue;
    let free: [number, number][] = [[from, to]];
    for (let k = i + 1; k < j; k++) { const m = by[k]; if (m.at - by[i].at < 8 || by[j].at - m.at < 8) continue; if ((m.from > from + 60 || m.to < to - 60) && m.from > from - 20 && m.to < to + 20 && m.to - m.from < 6000 && m.to - m.from < (to - from) * 0.9) continue; free = free.flatMap(([a, b]) => (m.to <= a + 5 || m.from >= b - 5 ? [[a, b]] : [[a, m.from], [m.to, b]].filter(([u, v]) => v - u > 20)) as [number, number][]); }
    for (const [a, b] of free) if (b - a >= Math.max(90, thick * 0.45)) out.push({ at: (by[i].at + by[j].at) / 2, from: a, to: b, thick, pen: Math.min(by[i].pen, by[j].pen), sure: Math.min(0.85, 0.5 + ((b - a) / (thick * 10)) * 0.25 + (USUAL.some((u) => Math.abs(u - thick) < 14) ? 0.2 : 0)) });
  }
  // Steps, shelves and hatching are many lines at the same distance. A wall is one pair.
  return out.filter((b) => { const same = out.filter((x) => x !== b && Math.abs(x.thick - b.thick) < 12 && Math.min(x.to, b.to) - Math.max(x.from, b.from) > (b.to - b.from) * 0.6); return !(same.some((x) => Math.abs(x.at - b.at - b.thick) < 14) && same.some((x) => Math.abs(b.at - x.at - b.thick) < 14)) && !(same.some((x) => Math.abs(Math.abs(x.at - b.at) - b.thick) < 14) && same.filter((x) => Math.abs(x.at - b.at) < b.thick * 4.2).length >= 2); });
}
/** The thicknesses that most of the length has. */
function thicknesses(b: Band[]): { list: number[]; crowd: boolean } {
  const sum = new Map<number, number>(); for (const x of b) { const k = Math.round(x.thick / 5) * 5; sum.set(k, (sum.get(k) ?? 0) + (x.to - x.from) * (x.sure >= 0.9 ? 2.5 : 1) * (USUAL.some((u) => Math.abs(u - x.thick) < 14) ? 1.25 : 1)); }
  const wide = [...sum].map(([k]) => [k, (sum.get(k - 5) ?? 0) + sum.get(k)! + (sum.get(k + 5) ?? 0)] as [number, number]).sort((x, y) => y[1] - x[1]), list: number[] = [], most = wide[0]?.[1] ?? 0;
  for (const [k, l] of wide) { if (l < most * 0.22 || list.length >= 4) break; if (!list.some((u) => Math.abs(u - k) <= 14)) list.push(k); } return { list, crowd: list.length >= 4 };
}
const middleBy = (v: [number, number][]): number => { const s = [...v].sort((a, b) => a[0] - b[0]), half = s.reduce((t, x) => t + x[1], 0) / 2; let t = 0; for (const [x, w] of s) { t += w; if (t >= half) return x; } return s.at(-1)?.[0] ?? 0; };
/** Every line is the face of one wall only. Where two bands share a line, the surer and longer one keeps it. */
function alone(b: Band[]): Band[] {
  const out: Band[] = []; for (const x of [...b].sort((p, q) => q.sure * 1000 + Math.min(4000, q.to - q.from) / 8 - (p.sure * 1000 + Math.min(4000, p.to - p.from) / 8))) if (!out.some((y) => Math.min(x.to, y.to) - Math.max(x.from, y.from) > Math.min(60, (x.to - x.from) / 2) && Math.abs(x.at - y.at) < (x.thick + y.thick) / 2 + 8)) out.push(x); return out;
}
const USUAL = [75, 100, 115, 150, 200, 230, 300, 345];
/** The long, thin parts of a filled shape that lie in one direction. */
function slabs(shape: Point[], d: Point, n: Point, min: number, max: number): Omit<Band, 'sure' | 'pen'>[] {
  const q = straight(shape).map((p) => ({ u: dot(p, d), v: dot(p, n) })), vs = [...new Set(q.map((p) => Math.round(p.v)))].sort((a, b) => a - b), out: Omit<Band, 'sure' | 'pen'>[] = []; if (vs.length > 200) return out;
  for (let i = 0; i + 1 < vs.length; i++) {
    const v = (vs[i] + vs[i + 1]) / 2, cuts: number[] = []; q.forEach((a, k) => { const b = q[(k + 1) % q.length]; if ((a.v > v) !== (b.v > v)) cuts.push(a.u + ((v - a.v) * (b.u - a.u)) / (b.v - a.v)); }); cuts.sort((a, b) => a - b);
    for (let k = 0; k + 1 < cuts.length; k += 2) { const from = cuts[k], to = cuts[k + 1], last = out.find((o) => Math.abs(o.at + o.thick / 2 - vs[i]) < 2 && Math.abs(o.from - from) < 15 && Math.abs(o.to - to) < 15); if (last) { const low = last.at - last.thick / 2; last.thick = vs[i + 1] - low; last.at = low + last.thick / 2; } else out.push({ at: v, from, to, thick: vs[i + 1] - vs[i] }); }
  }
  return out.filter((o) => o.thick >= min && o.thick <= max && o.to - o.from > o.thick * 1.6);
}
/** A quarter of a circle, as a door swings. */
function quarter(p: Point[]): { mid: Point; r: number; from: Point; to: Point } | null {
  if (p.length < 5) return null; const a = p[0], b = p[Math.floor(p.length / 2)], c = p.at(-1)!, D = 2 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y)); if (Math.abs(D) < 1) return null; const A = a.x * a.x + a.y * a.y, B = b.x * b.x + b.y * b.y, C = c.x * c.x + c.y * c.y, mid = { x: (A * (b.y - c.y) + B * (c.y - a.y) + C * (a.y - b.y)) / D, y: (A * (c.x - b.x) + B * (a.x - c.x) + C * (b.x - a.x)) / D }, r = far(mid, a);
  if (r < 350 || r > 1600 || p.some((q) => Math.abs(far(q, mid) - r) > r * 0.03)) return null; const sweep = Math.acos(Math.max(-1, Math.min(1, dot(unit(less(a, mid)), unit(less(c, mid)))))); return sweep > 0.9 && sweep < 1.85 ? { mid, r, from: a, to: c } : null;
}
/** Lets ends meet, and drops what stands alone, such as the frame of the sheet or a cupboard. */
function connected(walls: FoundWall[], openings: FoundOpening[]): Found {
  const near = (p: Point, y: FoundWall): boolean => { const d = unit(less(y.b, y.a)), t = dot(less(p, y.a), d); return Math.abs(dot(less(p, y.a), turn(d))) < y.thick / 2 + 30 && t > -40 && t < far(y.a, y.b) + 40; };
  const reach = (w: FoundWall, x: FoundWall) => (w.thick + x.thick) / 2 + 70;
  for (const w of walls) for (const end of ['a', 'b'] as const) {
    const d = unit(less(w[end], w[end === 'a' ? 'b' : 'a'])); let best: { at: Point; away: number } | null = null;
    for (const x of walls) { if (x === w) continue; const e = unit(less(x.b, x.a)), k = d.x * e.y - d.y * e.x; if (Math.abs(k) < 0.3) continue; const v = less(x.a, w[end]), t = (v.x * e.y - v.y * e.x) / k, u = (v.x * d.y - v.y * d.x) / k, over = Math.max(0, -u, u - far(x.a, x.b)); if (Math.abs(t) < reach(w, x) && over < reach(w, x) && (!best || Math.abs(t) < best.away)) best = { at: add(w[end], times(d, t)), away: Math.abs(t) }; }
    if (best) { if (end === 'a') { const k = dot(less(best.at, w.a), unit(less(w.b, w.a))); for (const o of openings) if (walls[o.wall] === w) o.at -= k; } w[end] = best.at; }
  }
  const touch = (a: FoundWall, b: FoundWall): boolean => [[a, b], [b, a]].some(([x, y]) => [x.a, x.b].some((p) => near(p, y)));
  // A line of measure in line with a face makes a wall too long. It ends where it meets the last wall across it.
  for (const [i, w] of walls.entries()) for (const end of ['a', 'b'] as const) {
    if (walls.some((x) => x !== w && near(w[end], x))) continue; const d = unit(less(w[end === 'a' ? 'b' : 'a'], w[end])), cuts = walls.flatMap((x) => { if (x === w) return []; const e = unit(less(x.b, x.a)), k = d.x * e.y - d.y * e.x; if (Math.abs(k) < 0.3) return []; const v = less(x.a, w[end]), t = (v.x * e.y - v.y * e.x) / k, u = (v.x * d.y - v.y * d.x) / k; return t > 60 && t < 1600 && t < far(w.a, w.b) * 0.5 && u > -60 && u < far(x.a, x.b) + 60 ? [t] : []; }), first = Math.min(...cuts); if (!cuts.length) continue;
    const whole = far(w.a, w.b); if (openings.some((o) => o.wall === i && o.kind !== 'gap' && (end === 'a' ? o.at - o.w / 2 < first : o.at + o.w / 2 > whole - first))) continue; w[end] = add(w[end], times(d, first)); if (end === 'a') for (const o of openings) if (o.wall === i) o.at -= first; openings = openings.filter((o) => o.wall !== i || (o.at > 0 && o.at < whole - first));
  }
  // What hangs loose at one end, is short and has no opening stands in a room. So does what nothing holds at all.
  for (let round = 0; round < 4; round++) {
    const drop = walls.map((w, i) => { if (openings.some((o) => o.wall === i && o.kind !== 'gap')) return false; const l = far(w.a, w.b), free = [w.a, w.b].filter((p) => !walls.some((x) => x !== w && near(p, x))).length; return (free === 1 && l < 1500) || (free === 2 && l < 3000); }); if (!drop.some(Boolean)) break;
    const at = new Map<number, number>(); walls.forEach((_, i) => { if (!drop[i]) at.set(i, at.size); }); openings = openings.filter((o) => at.has(o.wall)).map((o) => ({ ...o, wall: at.get(o.wall)! })); walls = walls.filter((_, i) => !drop[i]);
  }
  const group = walls.map((_, i) => i), top = (i: number): number => (group[i] === i ? i : (group[i] = top(group[i]))); walls.forEach((a, i) => walls.forEach((b, j) => { if (j > i && touch(a, b)) group[top(i)] = top(j); }));
  const sum = new Map<number, { n: number; l: number }>(); walls.forEach((w, i) => { const s = sum.get(top(i)) ?? { n: 0, l: 0 }; s.n++; s.l += far(w.a, w.b); sum.set(top(i), s); }); const doors = new Set(openings.filter((o) => o.kind !== 'gap').map((o) => top(o.wall)));
  // A frame lies round a drawing and has less in it than the drawing.
  const boxes = new Map<number, Point[]>(); walls.forEach((w, i) => { boxes.set(top(i), [...(boxes.get(top(i)) ?? []), w.a, w.b]); }); const box = (g: number) => boxOf(boxes.get(g)!), frame = (g: number) => { const a = box(g); return [...sum.keys()].some((o) => { if (o === g || sum.get(o)!.n <= sum.get(g)!.n) return false; const b = box(o); return a.x < b.x && a.y < b.y && a.x + a.w > b.x + b.w && a.y + a.h > b.y + b.h; }); };
  const best = [...sum].filter(([g]) => !frame(g)).sort((a, b) => (doors.has(b[0]) ? 1e7 : 0) + b[1].n * 1000 + b[1].l - ((doors.has(a[0]) ? 1e7 : 0) + a[1].n * 1000 + a[1].l))[0]; if (!best) return { walls: [], openings: [] };
  const keep = walls.map((_, i) => { if (frame(top(i))) return false; const s = sum.get(top(i))!; return top(i) === best[0] || (s.n >= 4 && s.n > best[1].n * 0.25 && doors.has(top(i))); }), number = new Map<number, number>(); walls.forEach((_, i) => { if (keep[i]) number.set(i, number.size); });
  return { walls: walls.filter((_, i) => keep[i]), openings: openings.filter((o) => keep[o.wall]).map((o) => ({ ...o, wall: number.get(o.wall)! })) };
}

/** Makes real walls of what was found. The outer ones are told by the fact that there is a room on one side only. */
export function takeOver(before: Plan | null, found: Found, speaks: Unit = 'm'): Plan {
  const p: Plan = before ? structuredClone(before) : emptyPlan(), put: { o: FoundOpening; w: FoundWall; along: Point }[] = [];
  for (const w of found.walls) { const a = cornerAt(p, w.a, 40), b = cornerAt(p, w.b, 40); if (a.id === b.id) continue; const snap = Math.round(w.thick); p.walls.push({ id: newID(), a: a.id, b: b.id, thick: snap, kind: snap >= 170 ? 'outer' : 'inner' }); }
  for (const o of found.openings) { const w = found.walls[o.wall], d = unit(less(w.b, w.a)); put.push({ o, w, along: add(w.a, times(d, o.at)) }); }
  const q = settled(p).plan;
  for (const { o, along } of put) {
    const near = q.walls.map((w) => { const [a, b] = ends(q, w), d = unit(less(b, a)), t = dot(less(along, a), d); return { w, a, b, d, t, away: Math.abs(dot(less(along, a), turn(d))) + Math.max(0, -t, t - far(a, b)) }; }).sort((x, y) => x.away - y.away)[0]; if (!near || near.away > 120) continue;
    const l = far(near.a, near.b), w = Math.min(o.w, l - 60); if (w < 300) continue; const at = Math.max(w / 2 + 20, Math.min(l - w / 2 - 20, near.t)), n = turn(near.d), side = o.side ? dot(less(o.side, along), n) : 1, hinge = o.hinge ? dot(less(o.hinge, along), near.d) : -1;
    const x: Opening = { id: newID(), wall: near.w.id, kind: o.kind, at, w: Math.round(w), h: usual(o.kind, speaks).h, sill: usual(o.kind, speaks).sill, flip: hinge > 0, swing: side < 0 }; if (!q.openings.some((y) => y.wall === x.wall && Math.abs(y.at - x.at) < (y.w + x.w) / 2)) q.openings.push(x);
  }
  return settled(q).plan;
}

/** Straight lines in a scanned drawing. `dark` holds one number for each dot, 1 for ink. `mm` is the size of one dot. */
export function linesOf(dark: Uint8Array, w: number, h: number, mm: number): Line[] {
  const out: Line[] = [], least = Math.max(8, Math.round(260 / mm)), hole = Math.max(1, Math.round(12 / mm));
  const scan = (n: number, m: number, at: (i: number, j: number) => number, lying: boolean): void => {
    let live: { from: number; to: number; first: number; last: number }[] = [];
    const end = (b: { from: number; to: number; first: number; last: number }) => { const thick = b.last - b.first + 1, l = b.to - b.from; if (l < thick * 1.6) return; const p = (u: number, v: number): Point => (lying ? { x: u * mm, y: v * mm } : { x: v * mm, y: u * mm }); if (thick * mm < 55) { const v = (b.first + b.last + 1) / 2; out.push({ points: [p(b.from, v), p(b.to, v)], dark: 1 }); } else if (thick * mm < 440) out.push({ points: [p(b.from, b.first), p(b.to, b.first), p(b.to, b.last + 1), p(b.from, b.last + 1), p(b.from, b.first)], fill: true, dark: 1 }); };
    for (let j = 0; j < m; j++) {
      const runs: [number, number][] = []; let from = -1, last = -1; for (let i = 0; i <= n; i++) { const on = i < n && at(i, j) === 1; if (on) { if (from < 0) from = i; last = i; } else if (from >= 0 && (i - last > hole || i === n)) { if (last + 1 - from >= least) runs.push([from, last + 1]); from = -1; } }
      const next: typeof live = [];
      // The glass of a window joins two pieces of wall for a few rows. They go on as they are.
      for (let i = live.length - 1; i >= 0; i--) { const q = live[i]; if (runs.some(([a, b]) => a <= q.from + 2 && b >= q.to - 2 && b - a > (q.to - q.from) * 1.18)) { q.last = j; next.push(q); live.splice(i, 1); } }
      for (const [a, b] of runs) { const i = live.findIndex((q) => Math.min(q.to, b) - Math.max(q.from, a) > 0.85 * Math.max(q.to - q.from, b - a)); if (i >= 0) { const q = live[i]; q.last = j; q.from = Math.min(q.from, a); q.to = Math.max(q.to, b); next.push(q); live.splice(i, 1); } else next.push({ from: a, to: b, first: j, last: j }); } live.forEach(end); live = next;
    } live.forEach(end);
  };
  scan(w, h, (i, j) => dark[j * w + i], true); scan(h, w, (i, j) => dark[i * w + j], false); return out;
}

/**
 * The map from a straight rectangle to four corners on a photograph, as nine numbers. Corners go round from the upper left one. Nothing comes back when three
 * of them lie in one line.
 */
export function squaring(corners: Point[], w: number, h: number): number[] | null {
  const from = [[0, 0], [w, 0], [w, h], [0, h]], m: number[][] = []; corners.forEach((c, i) => { const [x, y] = from[i]; m.push([x, y, 1, 0, 0, 0, -c.x * x, -c.x * y, c.x], [0, 0, 0, x, y, 1, -c.y * x, -c.y * y, c.y]); });
  for (let i = 0; i < 8; i++) { let p = i; for (let k = i + 1; k < 8; k++) if (Math.abs(m[k][i]) > Math.abs(m[p][i])) p = k; if (Math.abs(m[p][i]) < 1e-9) return null; [m[i], m[p]] = [m[p], m[i]]; for (let k = 0; k < 8; k++) if (k !== i) { const f = m[k][i] / m[i][i]; for (let j = i; j < 9; j++) m[k][j] -= f * m[i][j]; } }
  const out = m.map((r, i) => r[8] / r[i]); return out.every(Number.isFinite) ? [...out, 1] : null;
}

/** Names rooms by what is written in them, such as BED ROOM 1 or TOILET. Measures and notes are passed over. Says how many got a name. */
export function named(p: Plan, words: { s: string; at: Point }[]): number {
  const kinds = Object.entries(ROOMS).map(([k, r]) => [k, new RegExp(`(?<![a-z])(?:${r.words})(?![a-z])`, 'i')] as const), order = ['master', 'powder', 'servant', 'sitout', 'dress', 'utility', 'consult', 'treat', 'cabin', 'meeting']; kinds.sort((a, b) => (order.includes(b[0]) ? 1 : 0) - (order.includes(a[0]) ? 1 : 0)); let n = 0; const used = new Set<string>();
  for (const s of spaces(p)) {
    if (!s.room) continue; const mine = words.filter((w) => inside(w.at, s.line)).sort((a, b) => a.at.y - b.at.y || a.at.x - b.at.x), rows: { s: string; y: number }[] = []; for (const w of mine) { const l = rows.at(-1); if (l && Math.abs(l.y - w.at.y) < 120) l.s += ` ${w.s}`; else rows.push({ s: w.s, y: w.at.y }); }
    for (const t of [...rows.map((r) => r.s), rows.map((r) => r.s).join(' ')]) { const hit = kinds.find(([, re]) => re.test(t)); if (!hit) continue; const words1 = (t.match(/[A-Za-z][A-Za-z'./&-]*(?:\s+\d{1,2}(?![\d'"\u2032.]))?/g) ?? []).join(' ').replace(/\b(?:sq\.? ?ft|sq\.? ?m|sft|ft|mm|x|wide|lvl|level)\b.*$/i, '').replace(/\s+/g, ' ').trim().slice(0, 40), nice = words1 === words1.toUpperCase() ? words1.toLowerCase().replace(/^\w/, (c) => c.toUpperCase()).replace(/bed room/i, 'Bedroom').replace(/bath room/i, 'Bathroom') : words1; const r = p.rooms.find((x) => x.id === s.room!.id)!; let name = nice || ROOMS[hit[0]].title, k = 2; while (used.has(name)) name = `${nice} ${k++}`; used.add(name); r.kind = hit[0]; r.name = name; n++; break; }
  }
  return n;
}
