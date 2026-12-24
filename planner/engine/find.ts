import { type Point, add, dot, far, less, times, turn, unit } from './geometry.ts';
import { type Opening, type OpeningKind, type Plan, cornerAt, emptyPlan, ends, newID, settled } from './plan.ts';

/*
 * Finds walls, doors and windows in the lines of a drawing, by plain rules of geometry: two parallel lines as far apart as a wall is thick, a gap with a
 * quarter circle beside it, a gap with thin lines in it. Each find says how sure it is. Nothing of it counts until a person has taken it over.
 * All lengths are millimetres of the building.
 */
export interface Line { points: Point[]; fill?: boolean; dark?: number; curve?: boolean }
export interface FoundWall { a: Point; b: Point; thick: number; sure: number }
export interface FoundOpening { kind: OpeningKind; wall: number; at: number; w: number; sure: number; /** The middle of the swing, on the side to which the door opens. */ side?: Point; hinge?: Point }
export interface Found { walls: FoundWall[]; openings: FoundOpening[] }
interface Band { at: number; from: number; to: number; thick: number; sure: number }
interface Run { at: number; from: number; to: number; dark: number }

export function findWalls(lines: Line[], min = 60, max = 420): Found {
  const segs: { a: Point; b: Point; dark: number }[] = [], arcs: { mid: Point; r: number; from: Point; to: Point }[] = [], blocks: { points: Point[]; dark: number }[] = [];
  for (const l of lines) {
    if (l.curve) { const c = quarter(l.points); if (c) arcs.push(c); if (l.points.length > 40) continue; }
    if (l.fill && (l.dark ?? 0) > 0.35) blocks.push({ points: l.points, dark: l.dark ?? 1 });
    const v = straight(l.points); for (let i = 1; i < v.length; i++) if (far(v[i - 1], v[i]) >= 25) segs.push({ a: v[i - 1], b: v[i], dark: l.dark ?? 1 });
  }
  // The directions that the building has: the two that carry most of the length, at right angles or not.
  const way = new Map<number, number>(); for (const s of segs) { const t = Math.round((((Math.atan2(s.b.y - s.a.y, s.b.x - s.a.x) * 180) / Math.PI + 180) % 180) * 2) / 2 % 180, l = far(s.a, s.b); if (l > 250) way.set(t, (way.get(t) ?? 0) + l); }
  const total = [...way.values()].reduce((t, x) => t + x, 0), main = [...way].sort((a, b) => b[1] - a[1]).filter(([, l]) => l > total * 0.04), angles: number[] = []; for (const [t] of main) if (!angles.some((x) => Math.min(Math.abs(x - t), 180 - Math.abs(x - t)) < 4) && angles.length < 6) angles.push(t);
  const walls: FoundWall[] = [], openings: FoundOpening[] = [];
  for (const t of angles) {
    const d = { x: Math.cos((t * Math.PI) / 180), y: Math.sin((t * Math.PI) / 180) }, n = turn(d), runs: Run[] = [];
    for (const s of segs) { const l = far(s.a, s.b), u = unit(less(s.b, s.a)); if (Math.abs(dot(u, n)) > 0.02 || Math.abs(dot(less(s.b, s.a), n)) > 25) continue; const p = dot(s.a, d), q = dot(s.b, d); runs.push({ at: (dot(s.a, n) + dot(s.b, n)) / 2, from: Math.min(p, q), to: Math.max(p, q), dark: s.dark }); void l; }
    const rows = joined(runs), bands = pairs(rows, min, max);
    for (const b of blocks) for (const x of slabs(b.points, d, n, min, max)) if (!bands.some((y) => Math.abs(y.at - x.at) < 30 && y.from < x.to && x.from < y.to && Math.min(y.to, x.to) - Math.max(y.from, x.from) > (x.to - x.from) * 0.7)) bands.push({ ...x, sure: 0.9 }); else for (const y of bands) if (Math.abs(y.at - x.at) < 30 && y.from < x.to && x.from < y.to) y.sure = Math.max(y.sure, 0.92);
    // Pieces in one line become one wall, with an opening in each gap that looks like one.
    const lineUp = bands.sort((a, b) => a.at - b.at || a.from - b.from), used = new Set<Band>();
    for (const first of lineUp) {
      if (used.has(first)) continue; const row = lineUp.filter((b) => !used.has(b) && Math.abs(b.at - first.at) < 45 && Math.abs(b.thick - first.thick) < 60).sort((a, b) => a.from - b.from); let now: Band[] = [];
      const finish = () => { if (!now.length) return; const thick = middle(now.map((b) => b.thick)), at = weigh(now), from = now[0].from, to = Math.max(...now.map((b) => b.to)), sure = now.reduce((s, b) => s + b.sure * (b.to - b.from), 0) / now.reduce((s, b) => s + b.to - b.from, 0), point = (u: number): Point => add(times(d, u), times(n, at)), i = walls.length; walls.push({ a: point(from), b: point(to), thick, sure });
        for (let k = 1; k < now.length; k++) { const g0 = Math.max(...now.slice(0, k).map((b) => b.to)), g1 = now[k].from, w = g1 - g0; if (w < 300) continue; const o = gap(g0, g1, at, thick); if (o) openings.push({ ...o, wall: i, at: (g0 + g1) / 2 - from, w }); } now = []; };
      const gap = (g0: number, g1: number, at: number, thick: number): Omit<FoundOpening, 'wall' | 'at' | 'w'> | null => {
        const w = g1 - g0, left = add(times(d, g0), times(n, at)), right = add(times(d, g1), times(n, at)), near = arcs.filter((a) => a.r > w * 0.4 && a.r < w * 1.25 && (far(a.mid, left) < thick + w * 0.16 || far(a.mid, right) < thick + w * 0.16));
        if (near.length) { const a = near[0], two = near.length > 1 && far(near[0].mid, near[1].mid) > w * 0.6 && near[0].r < w * 0.75, side = [a.from, a.to].sort((x, y) => Math.abs(dot(y, n) - at) - Math.abs(dot(x, n) - at))[0]; return { kind: two ? 'double' : 'door', sure: 0.9, side, hinge: far(a.mid, left) < far(a.mid, right) ? left : right }; }
        const inside = rows.filter((r) => Math.abs(r.at - at) < thick / 2 + 12 && r.from < g0 + w * 0.2 && r.to > g1 - w * 0.2).length; if (inside >= 2 && w >= 400) return { kind: 'window', sure: inside >= 3 ? 0.85 : 0.65 };
        return w <= 2600 ? { kind: 'gap', sure: 0.4 } : null;
      };
      for (const b of row) { if (now.length) { const end = Math.max(...now.map((x) => x.to)), w = b.from - end; if (w > 60 && !gap(end, b.from, first.at, first.thick)) finish(); } now.push(b); used.add(b); } finish();
    }
  }
  return connected(walls, openings);
}

const middle = (a: number[]): number => [...a].sort((x, y) => x - y)[Math.floor(a.length / 2)], weigh = (b: Band[]): number => b.reduce((t, x) => t + x.at * (x.to - x.from), 0) / b.reduce((t, x) => t + x.to - x.from, 0);
/** Without the points in the middle of straight stretches. */
function straight(p: Point[]): Point[] { const out: Point[] = []; for (const q of p) { while (out.length > 1) { const a = out.at(-2)!, b = out.at(-1)!, u = unit(less(q, a)); if (Math.abs(dot(less(b, a), turn(u))) < 2 && dot(less(b, a), u) <= far(a, q)) out.pop(); else break; } out.push(q); } return out; }
/** Lines on top of each other or end to end become one. */
function joined(runs: Run[]): Run[] {
  const out: Run[] = [], groups: Run[][] = []; for (const r of [...runs].sort((a, b) => a.at - b.at)) { const g = groups.at(-1); if (g && r.at - g[0].at < 6) g.push(r); else groups.push([r]); }
  for (const g of groups) { g.sort((a, b) => a.from - b.from); let now: Run | null = null; for (const r of g) { if (now && r.from <= now.to + 8) { now.to = Math.max(now.to, r.to); now.dark = Math.max(now.dark, r.dark); } else { now = { ...r }; out.push(now); } } } return out;
}
/** Two lines, as far from each other as a wall is thick, with nothing between them. */
function pairs(rows: Run[], min: number, max: number): Band[] {
  const out: Band[] = [], by = [...rows].sort((a, b) => a.at - b.at);
  for (let i = 0; i < by.length; i++) {
    let free: [number, number][] = [[by[i].from, by[i].to]];
    for (let j = i + 1; j < by.length && free.length; j++) {
      const thick = by[j].at - by[i].at; if (thick > max) break; if (thick < 12) continue; const next: [number, number][] = [];
      for (const [f, t] of free) { const a = Math.max(f, by[j].from), b = Math.min(t, by[j].to); if (b - a < 20) { next.push([f, t]); continue; } if (thick >= min && b - a >= Math.max(120, thick * 0.6)) out.push({ at: (by[i].at + by[j].at) / 2, from: a, to: b, thick, sure: Math.min(0.85, 0.5 + ((b - a) / (thick * 10)) * 0.25 + (USUAL.some((u) => Math.abs(u - thick) < 14) ? 0.2 : 0)) }); if (a - f > 20) next.push([f, a]); if (t - b > 20) next.push([b, t]); }
      free = next;
    }
  }
  // Steps, shelves and hatching are many lines at the same distance. A wall is one pair.
  return out.filter((b) => { const same = out.filter((x) => x !== b && Math.abs(x.thick - b.thick) < 12 && Math.min(x.to, b.to) - Math.max(x.from, b.from) > (b.to - b.from) * 0.6); return !(same.some((x) => Math.abs(x.at - b.at - b.thick) < 14) && same.some((x) => Math.abs(b.at - x.at - b.thick) < 14)) && !(same.some((x) => Math.abs(Math.abs(x.at - b.at) - b.thick) < 14) && same.filter((x) => Math.abs(x.at - b.at) < b.thick * 4.2).length >= 2); });
}
const USUAL = [75, 100, 115, 150, 200, 230, 300, 345];
/** The long, thin parts of a filled shape that lie in one direction. */
function slabs(shape: Point[], d: Point, n: Point, min: number, max: number): Omit<Band, 'sure'>[] {
  const q = straight(shape).map((p) => ({ u: dot(p, d), v: dot(p, n) })), vs = [...new Set(q.map((p) => Math.round(p.v)))].sort((a, b) => a - b), out: Omit<Band, 'sure'>[] = []; if (vs.length > 200) return out;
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
  const reach = (w: FoundWall, x: FoundWall) => (w.thick + x.thick) / 2 + 70;
  for (const w of walls) for (const end of ['a', 'b'] as const) {
    const d = unit(less(w[end], w[end === 'a' ? 'b' : 'a'])); let best: { at: Point; away: number } | null = null;
    for (const x of walls) { if (x === w) continue; const e = unit(less(x.b, x.a)), k = d.x * e.y - d.y * e.x; if (Math.abs(k) < 0.3) continue; const v = less(x.a, w[end]), t = (v.x * e.y - v.y * e.x) / k, u = (v.x * d.y - v.y * d.x) / k, over = Math.max(0, -u, u - far(x.a, x.b)); if (Math.abs(t) < reach(w, x) && over < reach(w, x) && (!best || Math.abs(t) < best.away)) best = { at: add(w[end], times(d, t)), away: Math.abs(t) }; }
    if (best) { if (end === 'a') { const k = dot(less(best.at, w.a), unit(less(w.b, w.a))); for (const o of openings) if (walls[o.wall] === w) o.at -= k; } w[end] = best.at; }
  }
  const touch = (a: FoundWall, b: FoundWall): boolean => [[a, b], [b, a]].some(([x, y]) => [x.a, x.b].some((p) => { const d = unit(less(y.b, y.a)), t = dot(less(p, y.a), d); return Math.abs(dot(less(p, y.a), turn(d))) < y.thick / 2 + 30 && t > -40 && t < far(y.a, y.b) + 40; }));
  const group = walls.map((_, i) => i), top = (i: number): number => (group[i] === i ? i : (group[i] = top(group[i]))); walls.forEach((a, i) => walls.forEach((b, j) => { if (j > i && touch(a, b)) group[top(i)] = top(j); }));
  const sum = new Map<number, { n: number; l: number }>(); walls.forEach((w, i) => { const s = sum.get(top(i)) ?? { n: 0, l: 0 }; s.n++; s.l += far(w.a, w.b); sum.set(top(i), s); }); const doors = new Set(openings.filter((o) => o.kind !== 'gap').map((o) => top(o.wall))), best = [...sum].sort((a, b) => (doors.has(b[0]) ? 1e7 : 0) + b[1].n * 1000 + b[1].l - ((doors.has(a[0]) ? 1e7 : 0) + a[1].n * 1000 + a[1].l))[0]; if (!best) return { walls: [], openings: [] };
  const keep = walls.map((_, i) => { const s = sum.get(top(i))!; return top(i) === best[0] || (s.n >= 4 && s.n > best[1].n * 0.25 && doors.has(top(i))); }), number = new Map<number, number>(); walls.forEach((_, i) => { if (keep[i]) number.set(i, number.size); });
  return { walls: walls.filter((_, i) => keep[i]), openings: openings.filter((o) => keep[o.wall]).map((o) => ({ ...o, wall: number.get(o.wall)! })) };
}

/** Makes real walls of what was found. The outer ones are told by the fact that there is a room on one side only. */
export function takeOver(before: Plan | null, found: Found): Plan {
  const p: Plan = before ? structuredClone(before) : emptyPlan(), put: { o: FoundOpening; w: FoundWall; along: Point }[] = [];
  for (const w of found.walls) { const a = cornerAt(p, w.a, 40), b = cornerAt(p, w.b, 40); if (a.id === b.id) continue; const snap = Math.round(w.thick); p.walls.push({ id: newID(), a: a.id, b: b.id, thick: snap, kind: snap >= 170 ? 'outer' : 'inner' }); }
  for (const o of found.openings) { const w = found.walls[o.wall], d = unit(less(w.b, w.a)); put.push({ o, w, along: add(w.a, times(d, o.at)) }); }
  const q = settled(p).plan;
  for (const { o, along } of put) {
    const near = q.walls.map((w) => { const [a, b] = ends(q, w), d = unit(less(b, a)), t = dot(less(along, a), d); return { w, a, b, d, t, away: Math.abs(dot(less(along, a), turn(d))) + Math.max(0, -t, t - far(a, b)) }; }).sort((x, y) => x.away - y.away)[0]; if (!near || near.away > 120) continue;
    const l = far(near.a, near.b), w = Math.min(o.w, l - 60); if (w < 300) continue; const at = Math.max(w / 2 + 20, Math.min(l - w / 2 - 20, near.t)), n = turn(near.d), side = o.side ? dot(less(o.side, along), n) : 1, hinge = o.hinge ? dot(less(o.hinge, along), near.d) : -1;
    const x: Opening = { id: newID(), wall: near.w.id, kind: o.kind, at, w: Math.round(w), h: o.kind === 'window' ? 1200 : 2100, sill: o.kind === 'window' ? 900 : 0, flip: hinge > 0, swing: side < 0 }; if (!q.openings.some((y) => y.wall === x.wall && Math.abs(y.at - x.at) < (y.w + x.w) / 2)) q.openings.push(x);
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
      const next: typeof live = []; for (const [a, b] of runs) { const i = live.findIndex((q) => Math.min(q.to, b) - Math.max(q.from, a) > 0.85 * Math.max(q.to - q.from, b - a)); if (i >= 0) { const q = live[i]; q.last = j; q.from = Math.min(q.from, a); q.to = Math.max(q.to, b); next.push(q); live.splice(i, 1); } else next.push({ from: a, to: b, first: j, last: j }); } live.forEach(end); live = next;
    } live.forEach(end);
  };
  scan(w, h, (i, j) => dark[j * w + i], true); scan(h, w, (i, j) => dark[i * w + j], false); return out;
}
