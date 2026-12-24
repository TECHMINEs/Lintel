import { type Brief, type Link, type Side, type Wish } from './brief.ts';
import { type Box, type Point, area as areaOf, boxOf, inside } from './geometry.ts';
import { kindOf } from './rooms.ts';

/*
 * Finds places for the rooms of a brief inside an outline. It tries many thousand arrangements and keeps what serves the wishes best: rooms that belong
 * together side by side, daylight where people live, every room reached without walking through a bedroom, little passage. It knows nothing of walls
 * and doors yet. That is done by build.ts, from the boxes that come out here.
 */
export interface Task { wishes: Wish[]; links: Link[]; outline: Point[]; entrance: Side | null; seed: number; /** Walls stand on multiples of this, in millimetres. */ step?: number; /** Rooms that stay where they are. */ fixed: { wish: number; boxes: Box[] }[] }
export interface Arrangement { boxes: (Box | null)[]; /** Passages that the arrangement needs, beyond the rooms that were asked for. */ passages: Box[]; cost: number; faults: Fault[]; strategy: string }
export interface Fault { kind: 'light' | 'way' | 'link' | 'small' | 'slim' | 'side'; room: number; other?: number; link?: number; words?: string }

export const WALL = 115, DOOR = 950, PASSAGE = 1150;
const rng = (seed: number) => () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };

export const rightAngled = (shape: Point[]): boolean => shape.every((a, i) => { const b = shape[(i + 1) % shape.length]; return Math.abs(a.x - b.x) < 2 || Math.abs(a.y - b.y) < 2; });
/** Cuts a shape with right angles into as few boxes as an easy way finds, less what is taken already. Lying boxes first, or standing ones. */
export function boxesOf(shape: Point[], taken: Box[], lying: boolean): Box[] {
  const xs = [...new Set([...shape.map((p) => Math.round(p.x)), ...taken.flatMap((b) => [Math.round(b.x), Math.round(b.x + b.w)])])].sort((a, b) => a - b);
  const ys = [...new Set([...shape.map((p) => Math.round(p.y)), ...taken.flatMap((b) => [Math.round(b.y), Math.round(b.y + b.h)])])].sort((a, b) => a - b);
  const free = ys.slice(1).map((_, j) => xs.slice(1).map((_x, i) => { const c = { x: (xs[i] + xs[i + 1]) / 2, y: (ys[j] + ys[j + 1]) / 2 }; return inside(c, shape) && !taken.some((b) => c.x > b.x && c.x < b.x + b.w && c.y > b.y && c.y < b.y + b.h); }));
  const out: Box[] = [];
  for (let j = 0; j < free.length; j++) {
    for (let i = 0; i < free[j].length; i++) {
      if (!free[j][i]) continue;
      let w = 1, h = 1;
      const row = (y: number, n: number) => y < free.length && Array.from({ length: n }, (_, k) => free[y][i + k]).every(Boolean), column = (x: number, n: number) => x < free[j].length && Array.from({ length: n }, (_, k) => free[j + k]?.[x]).every(Boolean);
      if (lying) { while (free[j][i + w]) w++; while (row(j + h, w)) h++; } else { while (free[j + h]?.[i]) h++; while (column(i + w, h)) w++; }
      for (let y = j; y < j + h; y++) for (let x = i; x < i + w; x++) free[y][x] = false;
      out.push({ x: xs[i], y: ys[j], w: xs[i + w] - xs[i], h: ys[j + h] - ys[j] });
    }
  }
  return out.filter((b) => b.w >= 900 && b.h >= 900).sort((a, b) => b.w * b.h - a.w * a.h);
}

/** How long two boxes run along each other. */
export function shared(a: Box, b: Box): number {
  if (Math.abs(a.x + a.w - b.x) < 2 || Math.abs(b.x + b.w - a.x) < 2) return Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y);
  if (Math.abs(a.y + a.h - b.y) < 2 || Math.abs(b.y + b.h - a.y) < 2) return Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
  return 0;
}

interface Edge { along: 'x' | 'y'; at: number; from: number; to: number; side: 'N' | 'E' | 'S' | 'W' }
export function edgesOf(shape: Point[]): Edge[] {
  const clockwise = areaOf(shape) > 0;
  return shape.map((p, i) => {
    const q = shape[(i + 1) % shape.length], along = Math.abs(p.y - q.y) < 2 ? 'x' as const : 'y' as const, ahead = along === 'x' ? q.x > p.x : q.y > p.y;
    return { along, at: along === 'x' ? p.y : p.x, from: along === 'x' ? Math.min(p.x, q.x) : Math.min(p.y, q.y), to: along === 'x' ? Math.max(p.x, q.x) : Math.max(p.y, q.y), side: along === 'x' ? (ahead === clockwise ? 'N' as const : 'S' as const) : (ahead === clockwise ? 'E' as const : 'W' as const) };
  });
}
/** How much of a box lies on the outer walls, on each side. */
export function outer(b: Box, edges: Edge[]): Record<'N' | 'E' | 'S' | 'W', number> {
  const out = { N: 0, E: 0, S: 0, W: 0 };
  for (const e of edges) {
    if (e.along === 'x') { const at = e.side === 'N' ? b.y : b.y + b.h; if (Math.abs(at - e.at) < 2) out[e.side] = Math.max(out[e.side], Math.min(b.x + b.w, e.to) - Math.max(b.x, e.from)); }
    else { const at = e.side === 'W' ? b.x : b.x + b.w; if (Math.abs(at - e.at) < 2) out[e.side] = Math.max(out[e.side], Math.min(b.y + b.h, e.to) - Math.max(b.y, e.from)); }
  }
  return out;
}

/** The rooms where one comes in, the best first. */
const FIRST = ['entry', 'reception', 'sitout', 'shop', 'waiting', 'living', 'open', 'dining', 'walk'];
/** Whether one may go on from a room of this kind into the next. */
export function mayPass(from: string, to: string, linked: boolean): boolean {
  if (from === 'kitchen') return ['utility', 'store', 'pantry', 'servant', 'balcony', 'duct', 'dining'].includes(to);
  if (['bed', 'master', 'servant', 'cabin', 'consult', 'study', 'meeting'].includes(from)) return linked || (['balcony', 'dress'].includes(to) && from !== 'meeting');
  if (from === 'dress') return to === 'bath' || linked;
  if (from === 'treat') return linked;
  if (from === 'utility') return ['balcony', 'servant', 'store', 'duct'].includes(to);
  if (from === 'stair' || from === 'lift') return ['walk', 'entry', 'living'].includes(to);
  return !!kindOf(from).through;
}

interface Problem {
  n: number; kinds: string[]; target: number[]; links: Link[]; linkOf: Set<number>[]; edges: Edge[]; fixed: Map<number, Box[]>; frame: Box; bins: Box[]; wishes: Wish[]; entrance: Side | null; split: 'x' | 'y' | null;
  /** The number of rooms that were asked for. What comes after them are passages. */
  asked: number; step: number;
}

/** What is wrong with an arrangement, as one number, and room by room when it is asked for. */
function judge(q: Problem, at: Box[][], faults: Fault[] | null): number {
  const { n, kinds } = q;
  let cost = 0;
  const touch: number[][] = Array.from({ length: n }, () => []);
  for (let i = 0; i < n; i++) for (let j = i + 1; j < n; j++) { let l = 0; for (const a of at[i]) for (const b of at[j]) l = Math.max(l, shared(a, b)); if (l > 0) { touch[i][j] = l; touch[j][i] = l; } }
  const out = at.map((all) => { const o = { N: 0, E: 0, S: 0, W: 0 }; for (const b of all) { const x = outer(b, q.edges); for (const s of ['N', 'E', 'S', 'W'] as const) o[s] = Math.max(o[s], x[s]); } return o; });
  const f = q.frame;
  for (let i = 0; i < n; i++) {
    const k = kindOf(kinds[i]), b = at[i][0], w = Math.min(b.w, b.h) - WALL - 20, l = Math.max(b.w, b.h) - WALL - 20, a = (w * l) / 1e6;
    if (!q.fixed.has(i)) {
      if (kinds[i] === 'walk') { cost += a * 1.6; if (w > 2300) cost += (w - 2300) / 60; let leads = 0; for (let j = 0; j < n; j++) if ((touch[i][j] ?? 0) >= DOOR) leads++; if (leads < 3) cost += 26; }
      else {
        const wish = q.wishes[i];
        if (w < k.wide) { cost += 18 + ((k.wide - w) / k.wide) * 130; faults?.push({ kind: 'small', room: i, words: `${Math.round(w / 10) / 100} m wide` }); }
        if (a < k.least) { cost += 14 + ((k.least - a) / k.least) * 120; if (w >= k.wide) faults?.push({ kind: 'small', room: i, words: `${a.toFixed(1)} m²` }); }
        const off = a / q.target[i] - 1; cost += (off < 0 ? 26 : 9) * off * off * (wish?.area ? 5 : 1);
        const slim = l / Math.max(1, w); if (slim > (k.slim ?? 2)) { cost += 6 + (slim - (k.slim ?? 2)) * 22; if (slim > (k.slim ?? 2) * 1.25) faults?.push({ kind: 'slim', room: i }); }
        if (wish?.size) { const [s, t] = [...wish.size].sort((x, y) => x - y); cost += (Math.abs(w - s) / s + Math.abs(l - t) / t) * 45; }
      }
    }
    const lit = Math.max(out[i].N, out[i].E, out[i].S, out[i].W);
    if (k.zone === 'outside') { if (lit < Math.min(1500, l * 0.6)) { cost += 130; faults?.push({ kind: 'light', room: i }); } else if (lit < l * 0.8) cost += 14; }
    else if (k.light && lit < (k.wet ? 700 : 1200)) {
      let duct = false; if (k.wet) for (let j = 0; j < n; j++) if (['duct', 'balcony', 'utility'].includes(kinds[j]) && (touch[i][j] ?? 0) > 500) duct = true;
      let porch = false; if (k.light === 2) for (let j = 0; j < n; j++) if (['balcony', 'sitout'].includes(kinds[j]) && (touch[i][j] ?? 0) > 1500) porch = true;
      if (!duct && !porch) { cost += k.light === 2 ? 105 : 17; faults?.push({ kind: 'light', room: i }); }
    }
    else if (k.light === 2 && !k.wet) { const sides = (['N', 'E', 'S', 'W'] as const).filter((s) => out[i][s] > 1200).length; if (sides > 1) cost -= 1.5; }
    const side = q.wishes[i]?.side;
    if (side) { const cx = (b.x + b.w / 2 - f.x) / f.w, cy = (b.y + b.h / 2 - f.y) / f.h, tx = side.includes('E') ? 1 : side.includes('W') ? 0 : 0.5, ty = side.includes('S') ? 1 : side.includes('N') ? 0 : 0.5, dx = tx === 0.5 ? 0 : Math.abs(cx - tx), dy = ty === 0.5 ? 0 : Math.abs(cy - ty); cost += (dx + dy) * 55; if (dx > 0.5 || dy > 0.5) faults?.push({ kind: 'side', room: i, words: side }); }
  }
  // What was asked to lie together, and what usually does.
  q.links.forEach((l, i) => {
    const t = touch[l.a]?.[l.b] ?? 0;
    if (l.how === 'apart') { if (t > 0) { cost += 45; faults?.push({ kind: 'link', room: l.a, other: l.b, link: i }); } return; }
    if (t < (l.how === 'open' ? 1500 : DOOR)) { if (l.guess) { cost += 22; return; } cost += l.how === 'near' ? 70 : 115; faults?.push({ kind: 'link', room: l.a, other: l.b, link: i }); }
  });
  const near = (i: number, them: string[], price: number) => { let had = false, yes = false; for (let j = 0; j < n; j++) if (j !== i && them.includes(kinds[j])) { had = true; if ((touch[i][j] ?? 0) >= DOOR) yes = true; } if (had && !yes) cost += price; };
  for (let i = 0; i < n; i++) {
    const k = kinds[i];
    if (k === 'kitchen') { near(i, ['dining', 'living'], 24); near(i, ['utility'], 16); } else if (k === 'powder') { near(i, ['living', 'entry', 'dining', 'walk'], 10); for (const j of touch[i].keys()) if (kinds[j] === 'kitchen' && touch[i][j]) cost += 5; }
    else if (k === 'dining') near(i, ['living'], 10); else if (k === 'servant') near(i, ['kitchen', 'utility'], 8); else if (k === 'store') near(i, ['kitchen', 'utility', 'shop', 'open'], 5); else if (k === 'reception') near(i, ['waiting', 'open'], 12); else if (k === 'billing' || k === 'trial') near(i, ['shop'], 30); else if (k === 'dress') near(i, ['master', 'bed'], 40); else if (k === 'pantry') near(i, ['open', 'dining', 'kitchen', 'walk', 'shop'], 6);
    if (kindOf(k).wet) { let mate = false; for (let j = 0; j < n; j++) if (j !== i && kindOf(kinds[j]).wet && (touch[i][j] ?? 0) > 600) mate = true; if (!mate) cost += 3.5; }
  }
  // Going in, and on from room to room, without walking through somebody’s bedroom.
  let start = -1, best = Infinity;
  for (let i = 0; i < n; i++) {
    const r = FIRST.indexOf(kinds[i]); if (r < 0) continue;
    const s = q.entrance, l = s ? Math.max(...(['N', 'E', 'S', 'W'] as const).filter((x) => s.includes(x)).map((x) => out[i][x])) : Math.max(out[i].N, out[i].E, out[i].S, out[i].W);
    if (l < 1100) continue;
    if (r < best) { best = r; start = i; }
  }
  if (start < 0) { cost += 120; faults?.push({ kind: 'way', room: -1 }); start = Math.max(0, kinds.findIndex((k) => FIRST.includes(k))); }
  const reached = new Array<number>(n).fill(-1), line = [start]; reached[start] = 0;
  for (let h = 0; h < line.length; h++) {
    const i = line[h];
    if (h && !kindOf(kinds[i]).through && !q.linkOf[i].size && !['bed', 'master', 'servant', 'utility', 'stair'].includes(kinds[i])) continue;
    for (let j = 0; j < n; j++) if (reached[j] < 0 && (touch[i][j] ?? 0) >= (['duct', 'store', 'powder', 'pooja', 'trial'].includes(kinds[j]) ? 800 : DOOR) && mayPass(kinds[i], kinds[j], q.linkOf[i].has(j))) { reached[j] = reached[i] + 1; line.push(j); }
  }
  for (let i = 0; i < n; i++) {
    const k = kinds[i];
    if (reached[i] < 0) { if (k === 'duct') continue; cost += 135; faults?.push({ kind: 'way', room: i }); continue; }
    cost += Math.max(0, reached[i] - 3) * 4;
    if ((k === 'bed' || k === 'master') && reached[i] === 1 && kinds[start] !== 'walk') cost += 2;
    // A bathroom that belongs to nobody has to be open to everybody.
    if (k === 'bath' && !q.linkOf[i].size) { let open = false; for (let j = 0; j < n; j++) if (['walk', 'living', 'dining', 'entry', 'reception', 'waiting', 'open', 'shop'].includes(kinds[j]) && (touch[i][j] ?? 0) >= DOOR) open = true; if (!open) cost += 70; }
  }
  if (q.split) { let c1 = 0, n1 = 0, c2 = 0, n2 = 0; for (let i = 0; i < n; i++) { const z = kindOf(kinds[i]).zone, c = q.split === 'x' ? (at[i][0].x + at[i][0].w / 2 - f.x) / f.w : (at[i][0].y + at[i][0].h / 2 - f.y) / f.h; if (z === 'private') { c1 += c; n1++; } else if (z === 'public') { c2 += c; n2++; } } if (n1 && n2) cost += (0.42 - Math.min(0.42, Math.abs(c1 / n1 - c2 / n2))) * 60; }
  return cost;
}

/** An arrangement is written as one line for each box of the outline: rooms by their number, and −1 or −2 for “beside” and “below” after the two that they join. */
type Row = number[];
function place(row: Row, bin: Box, size: number[], strip: boolean[], at: Box[][], step: number): void {
  const kids: ([number, number] | null)[] = [], sum: number[] = [], stack: number[] = [], what: number[] = [];
  for (const t of row) { const id = kids.length; if (t >= 0) { kids.push(null); sum.push(size[t]); what.push(t); } else { const r = stack.pop()!, l = stack.pop()!; kids.push([l, r]); sum.push(sum[l] + sum[r]); what.push(t); } stack.push(id); }
  const go = (id: number, x: number, y: number, w: number, h: number): void => {
    const k = kids[id];
    if (!k) { at[what[id]] = [{ x, y, w, h }]; return; }
    const [l, r] = k, beside = what[id] === -1, whole = beside ? w : h, thin = (i: number) => !kids[i] && strip[what[i]];
    let first = thin(l) ? PASSAGE : thin(r) ? whole - PASSAGE : (whole * sum[l]) / (sum[l] + sum[r]);
    const origin = beside ? x : y, zero = beside ? bin.x : bin.y; first = zero + Math.round((origin + first - zero) / step) * step - origin;
    if (beside) { go(l, x, y, first, h); go(r, x + first, y, w - first, h); } else { go(l, x, y, w, first); go(r, x, y + first, w, h - first); }
  };
  if (stack.length) go(stack[0], bin.x, bin.y, bin.w, bin.h);
}
const valid = (row: Row): boolean => { let n = 0; for (const t of row) { if (t >= 0) n++; else if (--n < 1) return false; } return n === 1 || !row.length; };

/** Looks for a good arrangement by many small changes, at first also for the worse, later only for the better. */
function search(q: Problem, roll: () => number, steps: number): { at: Box[][]; cost: number } {
  const free = Array.from({ length: q.n }, (_, i) => i).filter((i) => !q.fixed.has(i)), size = q.target.map((a) => a), strip = q.kinds.map((k) => k === 'walk'), room = q.bins.map((b) => (b.w * b.h) / 1e6), pick = (n: number) => Math.floor(roll() * n);
  // Every box of the outline gets rooms for its area.
  const rows: Row[] = q.bins.map(() => []), left = [...room], order = [...free].sort(() => roll() - 0.5);
  const put = (row: Row, i: number) => { if (!row.length) { row.push(i); return; } const at = 1 + pick(row.length); row.splice(at, 0, i, roll() < 0.5 ? -1 : -2); if (!valid(row)) { row.splice(at, 2); row.push(i, roll() < 0.5 ? -1 : -2); } };
  for (const i of order) { let b = 0; for (let j = 1; j < left.length; j++) if (left[j] > left[b]) b = j; if (rows.some((r) => !r.length)) { const e = rows.findIndex((r) => !r.length); if (left[e] > size[i] * 0.4) b = e; } put(rows[b], i); left[b] -= size[i]; }
  const at: Box[][] = Array.from({ length: q.n }, (_, i) => q.fixed.get(i) ?? [{ x: 0, y: 0, w: 1, h: 1 }]);
  const scale = (): number => {
    let bad = 0;
    // Each box of the outline is filled completely, so its rooms share it by their size.
    rows.forEach((row, b) => { if (!row.length) { bad += room[b] * 12; return; } let want = 0; for (const t of row) if (t >= 0) want += size[t]; const ratio = room[b] / Math.max(0.1, want); if (ratio > 1.35 || ratio < 0.8) bad += Math.abs(Math.log(ratio)) * 40; place(row, q.bins[b], size, strip, at, q.step); });
    return bad;
  };
  let cost = scale() + judge(q, at, null), best = { at: at.map((x) => x), cost, rows: rows.map((r) => [...r]), size: [...size] }, heat = 60;
  const cool = Math.pow(0.25 / heat, 1 / steps);
  for (let s = 0; s < steps; s++, heat *= cool) {
    const was = rows.map((r) => r.slice()), grown = size.slice(), m = roll(), b = pick(rows.length), row = rows[b];
    if (m < 0.34 && free.length > 1) { const i = free[pick(free.length)], j = free[pick(free.length)]; if (i === j) continue; for (const r of rows) for (let k = 0; k < r.length; k++) r[k] = r[k] === i ? j : r[k] === j ? i : r[k]; }
    else if (m < 0.52) { if (row.length < 3) continue; let k = pick(row.length); while (row[k] >= 0) k = (k + 1) % row.length; row[k] = row[k] === -1 ? -2 : -1; }
    else if (m < 0.7) { if (row.length < 4) continue; const k = pick(row.length - 1); [row[k], row[k + 1]] = [row[k + 1], row[k]]; if (!valid(row)) { rows[b] = was[b]; continue; } }
    else if (m < 0.86) { const i = free[pick(free.length)], from = rows.findIndex((r) => r.includes(i)), r = rows[from]; if (r.length < 2 && rows.length > 1 && roll() < 0.8) continue; const k = r.indexOf(i); r.splice(k, 1); let depth = 0, cut = -1; for (let x = k; x < r.length; x++) { if (r[x] >= 0) depth++; else if (depth-- === 0) { cut = x; break; } } if (cut < 0) { cut = r.findIndex((t) => t < 0); } if (cut >= 0) r.splice(cut, 1); if (!valid(r)) { was.forEach((x, y) => { rows[y] = x; }); continue; } put(rows[rows.length > 1 && roll() < 0.5 ? pick(rows.length) : from], i); }
    else { const i = free[pick(free.length)]; size[i] = Math.max(q.target[i] * 0.7, Math.min(q.target[i] * 1.5, size[i] * (0.82 + roll() * 0.4))); }
    const next = scale() + judge(q, at, null);
    if (next <= cost || roll() < Math.exp((cost - next) / heat)) { cost = next; if (cost < best.cost - 1e-6) best = { at: at.map((x) => x), cost, rows: rows.map((r) => [...r]), size: [...size] }; }
    else { was.forEach((r, i) => { rows[i] = r; }); grown.forEach((v, i) => { size[i] = v; }); }
  }
  return { at: best.at, cost: best.cost };
}

/** How large each room should be so that together they fill the outline: living rooms and bedrooms take up what is over, a bathroom doesn’t. */
export function targets(wishes: Wish[], whole: number, passages: number): number[] {
  const base = wishes.map((w) => w.area ?? kindOf(w.kind).area), way = passages * Math.sqrt(whole) * 1.0 * (PASSAGE / 1000), most = (w: Wish) => (w.area ? 1.12 : { bath: 1.7, powder: 1.5, stair: 1.15, lift: 1.1, duct: 1.5, store: 2.2, pooja: 1.8, utility: 1.8, dress: 1.8, entry: 2, balcony: 1.9, garage: 1.4, trial: 1.5, billing: 1.8, server: 2, servant: 1.6, kitchen: 2.2 }[w.kind] ?? 9), least = (w: Wish) => Math.min(1, Math.max(kindOf(w.kind).least * 1.05 / (w.area ?? kindOf(w.kind).area), w.area ? 0.92 : 0.45));
  const out = [...base]; let free = Math.max(1, whole - way);
  const set = new Set<number>();
  for (let round = 0; round < 12; round++) {
    const open = base.map((_, i) => i).filter((i) => !set.has(i)); if (!open.length) break;
    const k = (free - [...set].reduce((t, i) => t + out[i], 0)) / open.reduce((t, i) => t + base[i], 0); let moved = false;
    for (const i of open) { const f = Math.max(least(wishes[i]), Math.min(most(wishes[i]), k)); if (Math.abs(f - k) > 1e-6) { out[i] = base[i] * f; set.add(i); moved = true; } else out[i] = base[i] * k; }
    if (!moved) break; free = Math.max(1, whole - way);
  }
  return out;
}

/** Whether two arrangements are really different, and not the same one in a mirror. 0 is the same, 1 has nothing in common. */
export function difference(a: Arrangement, b: Arrangement, frame: Box): number {
  const n = Math.min(a.boxes.length, b.boxes.length), pairs = (x: Arrangement) => { const s = new Set<number>(); for (let i = 0; i < n; i++) for (let j = i + 1; j < n; j++) if (x.boxes[i] && x.boxes[j] && shared(x.boxes[i]!, x.boxes[j]!) > 600) s.add(i * 100 + j); return s; }, p = pairs(a), q = pairs(b), both = [...p].filter((x) => q.has(x)).length, alike = both / Math.max(1, p.size + q.size - both);
  const mid = (x: Box, fx: boolean, fy: boolean) => { const u = (x.x + x.w / 2 - frame.x) / frame.w, v = (x.y + x.h / 2 - frame.y) / frame.h; return [fx ? 1 - u : u, fy ? 1 - v : v]; };
  let apart = Infinity;
  for (const fx of [false, true]) for (const fy of [false, true]) { let d = 0, c = 0; for (let i = 0; i < n; i++) if (a.boxes[i] && b.boxes[i]) { const [u, v] = mid(a.boxes[i]!, false, false), [s, t] = mid(b.boxes[i]!, fx, fy); d += Math.hypot(u - s, v - t); c++; } apart = Math.min(apart, d / Math.max(1, c)); }
  return 0.5 * (1 - alike) + 0.5 * Math.min(1, apart * 2.4);
}

/** Several arrangements that differ in their idea, the best of each. */
export function arrange(task: Task, many = 3, effort = 1): Arrangement[] {
  const frame = boxOf(task.outline), edges = edgesOf(task.outline), fixed = new Map(task.fixed.map((f) => [f.wish, f.boxes])), taken = task.fixed.flatMap((f) => f.boxes), found: Arrangement[] = [], roll = rng(task.seed);
  const homes = task.wishes.length - task.fixed.length, ways = homes <= 3 ? [0] : homes <= 5 ? [0, 1] : homes <= 9 ? [1, 0, 1] : [1, 2, 1];
  const ideas = ways.flatMap((passages, i) => [{ passages, split: null as Problem['split'], lying: i % 2 === 0, name: passages ? 'passage' : 'hall' }, { passages, split: (i % 2 ? 'x' : 'y') as Problem['split'], lying: i % 2 === 1, name: passages ? 'zones' : 'hall' }]);
  for (const idea of ideas) {
    const bins = boxesOf(task.outline, taken, idea.lying), whole = bins.reduce((t, b) => t + b.w * b.h, 0) / 1e6;
    if (!bins.length) continue;
    const kinds = [...task.wishes.map((w) => w.kind), ...Array<string>(idea.passages).fill('walk')], open = task.wishes.map((_, i) => i).filter((i) => !fixed.has(i)), t = targets(open.map((i) => task.wishes[i]), whole, idea.passages), target = kinds.map((k, i) => (k === 'walk' && i >= task.wishes.length ? Math.max(3, Math.sqrt(whole) * 1.0) : 1));
    open.forEach((i, k) => { target[i] = t[k]; }); for (const [i, b] of fixed) target[i] = b.reduce((x, y) => x + y.w * y.h, 0) / 1e6;
    const linkOf = kinds.map(() => new Set<number>()); for (const l of task.links) if (l.how === 'attached' || l.how === 'open') { linkOf[l.a].add(l.b); linkOf[l.b].add(l.a); }
    const q: Problem = { n: kinds.length, kinds, target, links: task.links, linkOf, edges, fixed, frame, bins, wishes: task.wishes, entrance: task.entrance, split: idea.split, asked: task.wishes.length, step: task.step ?? 50 };
    for (let r = 0; r < 3; r++) {
      const got = search(q, roll, Math.round((2600 + 700 * kinds.length) * effort)), faults: Fault[] = [], cost = judge({ ...q, split: null }, got.at, faults);
      // A passage that nobody needs belongs to the room that is open to it.
      found.push({ boxes: got.at.slice(0, task.wishes.length).map((x) => x[0]), passages: got.at.slice(task.wishes.length).map((x) => x[0]), cost, faults, strategy: idea.name });
    }
  }
  found.sort((a, b) => a.cost - b.cost);
  const out: Arrangement[] = [];
  for (const need of [0.3, 0.2, 0.12]) { for (const f of found) { if (out.length >= many) break; if (out.includes(f)) continue; if (out.length && f.cost > out[0].cost + 90 && need > 0.15) continue; if (out.every((o) => difference(o, f, frame) >= need)) out.push(f); } }
  return out;
}
