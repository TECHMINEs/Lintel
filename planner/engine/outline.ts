import { type Point, area, far } from './geometry.ts';
import { type Plan, spaces } from './plan.ts';
import type { Ask } from './project.ts';

/** The corners of a floor from its measures. A dent that would leave nothing is made smaller. */
export function shapeOf(a: Ask): Point[] {
  const { w, h } = a, cw = Math.min(a.cw, w - 900), ch = Math.min(a.ch, h - 900), p = (x: number, y: number): Point => ({ x: Math.round(x * 10) / 10, y: Math.round(y * 10) / 10 });
  if (a.shape === 'rect' || cw < 300 || ch < 300) return [p(0, 0), p(w, 0), p(w, h), p(0, h)];
  if (a.shape === 'L') { const at: Record<Ask['corner'], Point[]> = { NE: [p(0, 0), p(w - cw, 0), p(w - cw, ch), p(w, ch), p(w, h), p(0, h)], NW: [p(cw, 0), p(w, 0), p(w, h), p(0, h), p(0, ch), p(cw, ch)], SE: [p(0, 0), p(w, 0), p(w, h - ch), p(w - cw, h - ch), p(w - cw, h), p(0, h)], SW: [p(0, 0), p(w, 0), p(w, h), p(cw, h), p(cw, h - ch), p(0, h - ch)] }; return at[a.corner]; }
  if (a.shape === 'T') { const s = Math.min(cw, w / 2 - 450); return [p(0, 0), p(w, 0), p(w, h - ch), p(w - s, h - ch), p(w - s, h), p(s, h), p(s, h - ch), p(0, h - ch)]; }
  const s = (w - cw) / 2; return [p(0, 0), p(s, 0), p(s, ch), p(w - s, ch), p(w - s, 0), p(w, 0), p(w, h), p(0, h)];
}

/** The outside of what has been drawn, along the middle of its outer walls. Nothing comes back when it isn’t one closed shape. */
export function rim(p: Plan): Point[] | null {
  const n = new Map<string, number>(), all = spaces(p); for (const s of all) for (const w of s.walls) n.set(w.id, (n.get(w.id) ?? 0) + 1);
  const sides = all.flatMap((s) => s.walls.filter((w) => n.get(w.id) === 1)).map((w) => ({ from: w.from, to: w.to })); if (sides.length < 3) return null;
  const loops: Point[][] = []; while (sides.length) { const first = sides.shift()!, line = [first.from]; let at = first.to; for (;;) { if (far(at, line[0]) < 2) break; const i = sides.findIndex((s) => far(s.from, at) < 2); if (i < 0) return null; line.push(at); at = sides[i].to; sides.splice(i, 1); } loops.push(line); }
  loops.sort((a, b) => Math.abs(area(b)) - Math.abs(area(a))); if (loops.length > 1 && Math.abs(area(loops[1])) > 1e5) { const whole = Math.abs(area(loops[0])), rooms = all.reduce((t, s) => t + s.gross, 0); if (rooms > whole * 1.001) return null; }
  // Corners in the middle of a straight side say nothing.
  const l = loops[0]; return l.filter((q, i) => { const a = l[(i + l.length - 1) % l.length], b = l[(i + 1) % l.length]; return Math.abs((q.x - a.x) * (b.y - q.y) - (q.y - a.y) * (b.x - q.x)) > 1; });
}
