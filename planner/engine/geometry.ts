/*
 * Points, lines and shapes on the plan. X grows to the right and Y downwards, both in millimetres. Nothing here knows of walls or rooms.
 */
export interface Point { x: number; y: number }
export interface Box { x: number; y: number; w: number; h: number }

/** Closer than this, two points are one. It is finer than anybody builds and coarser than arithmetic errs. */
export const NEAR = 1;

export const add = (a: Point, b: Point): Point => ({ x: a.x + b.x, y: a.y + b.y });
export const less = (a: Point, b: Point): Point => ({ x: a.x - b.x, y: a.y - b.y });
export const times = (a: Point, k: number): Point => ({ x: a.x * k, y: a.y * k });
export const dot = (a: Point, b: Point): number => a.x * b.x + a.y * b.y;
export const cross = (a: Point, b: Point): number => a.x * b.y - a.y * b.x;
export const long = (a: Point): number => Math.hypot(a.x, a.y);
export const far = (a: Point, b: Point): number => Math.hypot(a.x - b.x, a.y - b.y);
export const same = (a: Point, b: Point, within = NEAR): boolean => far(a, b) <= within;
export const unit = (a: Point): Point => { const n = long(a) || 1; return { x: a.x / n, y: a.y / n }; };
/** A quarter turn. Of a wall that goes to the right, this is the side below it. */
export const turn = (a: Point): Point => ({ x: -a.y, y: a.x });
export const between = (a: Point, b: Point, t = 0.5): Point => ({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t });
export const clamp = (n: number, low: number, high: number): number => Math.max(low, Math.min(high, n));

/** The nearest place on a line from a to b: how far along it, from 0 to 1, how far away, and where. */
export function onLine(p: Point, a: Point, b: Point): { t: number; away: number; at: Point } {
  const d = less(b, a), n = dot(d, d);
  const t = n ? clamp(dot(less(p, a), d) / n, 0, 1) : 0;
  const at = between(a, b, t);
  return { t, away: far(p, at), at };
}

/** Where two lines cross, each only as long as it is. Lines that run along each other don't cross. */
export function crossing(a: Point, b: Point, c: Point, d: Point): { at: Point; t: number; u: number } | null {
  const r = less(b, a), s = less(d, c), k = cross(r, s);
  if (Math.abs(k) < 1e-9 * long(r) * long(s)) return null;
  const t = cross(less(c, a), s) / k, u = cross(less(c, a), r) / k;
  const slack = NEAR / Math.max(1, long(r)), slip = NEAR / Math.max(1, long(s));
  if (t < -slack || t > 1 + slack || u < -slip || u > 1 + slip) return null;
  return { at: between(a, b, clamp(t, 0, 1)), t, u };
}

/** Where two endless lines meet, each given by a point and a direction. */
export function meet(a: Point, along: Point, b: Point, other: Point): Point | null {
  const k = cross(along, other);
  if (Math.abs(k) < 1e-6) return null;
  return add(a, times(along, cross(less(b, a), other) / k));
}

/** Positive when the points go round clockwise as one sees them, because Y grows downwards. */
export function area(shape: Point[]): number {
  let sum = 0;
  for (let i = 0; i < shape.length; i++) sum += cross(shape[i], shape[(i + 1) % shape.length]);
  return sum / 2;
}

export function inside(p: Point, shape: Point[]): boolean {
  let yes = false;
  for (let i = 0, j = shape.length - 1; i < shape.length; j = i++) {
    const a = shape[i], b = shape[j];
    if ((a.y > p.y) !== (b.y > p.y) && p.x < ((b.x - a.x) * (p.y - a.y)) / (b.y - a.y) + a.x) yes = !yes;
  }
  return yes;
}

/** How far a point is from the edge of a shape. */
export function toEdge(p: Point, shape: Point[]): number {
  let least = Infinity;
  for (let i = 0; i < shape.length; i++) least = Math.min(least, onLine(p, shape[i], shape[(i + 1) % shape.length]).away);
  return least;
}

export function boxOf(points: Point[]): Box {
  if (!points.length) return { x: 0, y: 0, w: 0, h: 0 };
  let x1 = Infinity, y1 = Infinity, x2 = -Infinity, y2 = -Infinity;
  for (const p of points) { x1 = Math.min(x1, p.x); y1 = Math.min(y1, p.y); x2 = Math.max(x2, p.x); y2 = Math.max(y2, p.y); }
  return { x: x1, y: y1, w: x2 - x1, h: y2 - y1 };
}

/** The place in a shape with the most room around it, for a name or for a piece of furniture. A finer and finer net finds it. */
export function heart(shape: Point[], holes: Point[][] = []): { at: Point; room: number } {
  const b = boxOf(shape);
  const free = (p: Point): number => {
    if (!inside(p, shape) || holes.some((h) => inside(p, h))) return -toEdge(p, shape);
    return Math.min(toEdge(p, shape), ...holes.map((h) => toEdge(p, h)));
  };
  let best = { at: { x: b.x + b.w / 2, y: b.y + b.h / 2 }, room: -Infinity };
  let step = Math.max(b.w, b.h) / 12 || 1;
  const look = (cx: number, cy: number, reach: number) => {
    for (let x = cx - reach; x <= cx + reach + 0.1; x += step) {
      for (let y = cy - reach; y <= cy + reach + 0.1; y += step) {
        const room = free({ x, y });
        if (room > best.room + 0.5) best = { at: { x, y }, room };
      }
    }
  };
  look(b.x + b.w / 2, b.y + b.h / 2, Math.max(b.w, b.h) / 2);
  for (let i = 0; i < 6; i++) { const reach = step * 1.5; step /= 2.5; look(best.at.x, best.at.y, reach); }
  return best;
}

/** The four corners of something that is turned by so many degrees about its middle. */
export function corners(i: { x: number; y: number; w: number; h: number; a: number }): Point[] {
  const r = (i.a * Math.PI) / 180, c = Math.cos(r), s = Math.sin(r);
  return [[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([u, v]) => {
    const x = (u * i.w) / 2, y = (v * i.h) / 2;
    return { x: i.x + x * c - y * s, y: i.y + x * s + y * c };
  });
}

/** Whether two shapes without dents overlap by more than a little. */
export function overlap(a: Point[], b: Point[], little = 5): boolean {
  for (const shape of [a, b]) {
    for (let i = 0; i < shape.length; i++) {
      const side = less(shape[(i + 1) % shape.length], shape[i]);
      if (long(side) < 1e-6) continue;
      const away = unit(turn(side));
      const reach = (s: Point[]): [number, number] => { const d = s.map((p) => dot(p, away)); return [Math.min(...d), Math.max(...d)]; };
      const [a1, a2] = reach(a), [b1, b2] = reach(b);
      if (Math.min(a2, b2) - Math.max(a1, b1) <= little) return false;
    }
  }
  return true;
}
