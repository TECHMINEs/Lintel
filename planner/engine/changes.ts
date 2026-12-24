import { type Point, add, dot, far, less, times, turn, unit } from './geometry.ts';
import { type Plan, type Wall, ends } from './plan.ts';

/*
 * What is pulled down and what is new between two plans of the same building. Walls are compared stretch by stretch, because half a wall may stay while the
 * other half goes. A wall that only moved by a finger's breadth is the same wall.
 */
export interface Stretch { from: Point; to: Point; thick: number }
export interface Changes { gone: Stretch[]; fresh: Stretch[]; /** In metres, along the middle of the walls. */ pulled: number; built: number; doorsGone: number; doorsNew: number }
const SAME = 40;

/** The stretches of the walls of one plan that have no wall at the same place in the other. Openings of the other plan count as wall, as long as the wall goes on behind them. */
function without(a: Plan, b: Plan): Stretch[] {
  const out: Stretch[] = [], real = (w: Wall) => w.kind !== 'none';
  for (const w of a.walls.filter(real)) {
    const [p, q] = ends(a, w), l = far(p, q), d = unit(less(q, p)), n = turn(d); let free: [number, number][] = [[0, l]];
    for (const x of b.walls.filter(real)) { const [c, e] = ends(b, x), f = unit(less(e, c)); if (Math.abs(dot(f, n)) > 0.03 || Math.abs(dot(less(c, p), n)) > SAME || Math.abs(dot(less(e, p), n)) > SAME) continue; const u = dot(less(c, p), d), v = dot(less(e, p), d), lo = Math.min(u, v) - x.thick / 2 - 20, hi = Math.max(u, v) + x.thick / 2 + 20; free = free.flatMap(([s, t]) => (hi <= s || lo >= t ? [[s, t]] : [[s, lo], [hi, t]].filter(([g, h]) => h - g > 1)) as [number, number][]); }
    for (const [s, t] of free) if (t - s > 90) out.push({ from: add(p, times(d, s)), to: add(p, times(d, t)), thick: w.thick });
  }
  return out;
}
export function changes(before: Plan, after: Plan): Changes {
  const gone = without(before, after), fresh = without(after, before), sum = (s: Stretch[]) => s.reduce((t, x) => t + far(x.from, x.to), 0) / 1000;
  const at = (p: Plan) => p.openings.filter((o) => o.kind !== 'gap').map((o) => { const w = p.walls.find((x) => x.id === o.wall)!, [c, d] = ends(p, w); return { q: add(c, times(unit(less(d, c)), o.at)), kind: o.kind === 'window' ? 'w' : 'd' }; }), A = at(before), B = at(after), alone = (x: typeof A, y: typeof A) => x.filter((o) => !y.some((k) => k.kind === o.kind && far(k.q, o.q) < 250)).length;
  return { gone, fresh, pulled: sum(gone), built: sum(fresh), doorsGone: alone(A, B), doorsNew: alone(B, A) };
}
/** A stretch of wall as a shape. */
export function body(s: Stretch): Point[] { const d = unit(less(s.to, s.from)), n = times(turn(d), s.thick / 2); return [add(s.from, n), add(s.to, n), less(s.to, n), less(s.from, n)]; }
