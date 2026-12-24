import { type Piece } from './catalogue.ts';
import { type Point, area, boxOf } from './geometry.ts';

/*
 * Reads drawings of CAD programs in their text form (DXF): one symbol as a piece of furniture, or a whole plan to be traced. Only flat lines are taken over,
 * and what was left out is said.
 */
export interface Cad { blocks: string[]; hasDrawing: boolean; /** Millimetres for one unit of the drawing, or null when the file doesn’t say. */ unit: number | null; lines(block?: string): { lines: Point[][]; layers: string[]; left: string[] } }
export class NoCad extends Error {}
const UNIT: Record<number, number> = { 1: 25.4, 2: 304.8, 4: 1, 5: 10, 6: 1000, 10: 914.4 };
interface Thing { kind: string; p: [number, string][]; verts?: [number, number, number][] }

export function readCad(text: string): Cad {
  if (/^AC10\d\d/.test(text)) throw new NoCad('This is a DWG file. Save it as DXF in the CAD program, or export it as PDF.');
  if (/^AutoCAD Binary/i.test(text) || text.includes('\0')) throw new NoCad('This is a binary DXF. Save it once more as a text DXF, for example “AutoCAD 2010 DXF”.');
  if (text.length > 40e6) throw new NoCad('This drawing is larger than 40 MB. Save only the plan that you need.');
  const rows = text.replace(/^\uFEFF/, '').split(/\r\n?|\n/), things: Thing[] = [], blocks = new Map<string, { base: [number, number]; list: Thing[] }>(), model: Thing[] = []; let one: Thing | null = null, unit: number | null = null;
  for (let k = 0; k + 1 < rows.length; k += 2) { const n = Number(rows[k].trim()), v = rows[k + 1].trim(); if (n === 9 && v === '$INSUNITS') unit = UNIT[Number(rows[k + 3])] ?? null; if (n === 0) { one = { kind: v.toUpperCase(), p: [] }; things.push(one); } else if (one) one.p.push([n, v]); }
  const str = (e: Thing, c: number, d = '') => e.p.find((q) => q[0] === c)?.[1] ?? d, num = (e: Thing, c: number, d = 0) => { const x = Number(str(e, c, String(d))); return Number.isFinite(x) ? x : d; }, xy = (e: Thing, i = 0): [number, number] => [num(e, 10 + i), num(e, 20 + i)];
  let part = '', block: { base: [number, number]; list: Thing[] } | null = null;
  for (let k = 0; k < things.length; k++) {
    const e = things[k], t = e.kind; if (t === 'SECTION') { part = str(e, 2); continue; } if (t === 'ENDSEC') { part = ''; block = null; continue; } if (t === 'BLOCK' && part === 'BLOCKS') { block = { base: xy(e), list: [] }; blocks.set(str(e, 2), block); continue; } if (t === 'ENDBLK') { block = null; continue; }
    if (t === 'POLYLINE') { e.verts = []; while (things[k + 1]?.kind === 'VERTEX') { const v = things[++k]; e.verts.push([...xy(v), num(v, 42)]); } if (things[k + 1]?.kind === 'SEQEND') k++; }
    if (part === 'ENTITIES' && num(e, 67) === 0) model.push(e); if (part === 'BLOCKS' && block) block.list.push(e);
  }
  if (!model.length && !blocks.size) throw new NoCad('There is no drawing in this file. It has to be a DXF in text form.');
  const lines = (name = ''): { lines: Point[][]; layers: string[]; left: string[] } => {
    const out: Point[][] = [], layers: string[] = [], left = new Set<string>(); let dots = 0, visits = 0;
    const curve = (cx: number, cy: number, r: number, a: number, sweep: number): [number, number][] => { const n = Math.min(96, Math.max(3, Math.ceil(Math.abs(sweep) / (Math.PI / 18)))); return Array.from({ length: n + 1 }, (_, i) => [cx + r * Math.cos(a + (i * sweep) / n), cy + r * Math.sin(a + (i * sweep) / n)]); };
    const poly = (v: [number, number, number][], closed: boolean): [number, number][] => { if (v.length < 2) return []; const l: [number, number][] = [[v[0][0], v[0][1]]]; for (let i = 0; i < (closed ? v.length : v.length - 1); i++) { const [x, y, b] = v[i], [u, w] = v[(i + 1) % v.length], dx = u - x, dy = w - y; if (b && Math.hypot(dx, dy) > 1e-10) { const d = (1 - b * b) / (4 * b), cx = (x + u) / 2 - dy * d, cy = (y + w) / 2 + dx * d; l.push(...curve(cx, cy, Math.hypot(x - cx, y - cy), Math.atan2(y - cy, x - cx), 4 * Math.atan(b)).slice(1)); } else l.push([u, w]); } return l; };
    type T = (q: [number, number]) => [number, number];
    const walk = (list: Thing[], move: T, deep: number, on: string): void => {
      if (deep > 12) { left.add('blocks inside themselves'); return; }
      for (const e of list) {
        if (++visits > 200000) { left.add('everything after the first 200,000 lines'); return; } const t = e.kind, layer = str(e, 8, '0') === '0' ? on : str(e, 8); let q: [number, number][] = [];
        if (t === 'LINE') q = [xy(e), xy(e, 1)];
        else if (t === 'LWPOLYLINE') { const v: [number, number, number][] = []; let last: [number, number, number] | null = null; for (const [c, n] of e.p) { if (c === 10) { last = [Number(n), 0, 0]; v.push(last); } else if (last && c === 20) last[1] = Number(n); else if (last && c === 42) last[2] = Number(n); } q = poly(v, (num(e, 70) & 1) === 1); }
        else if (t === 'POLYLINE') q = poly(e.verts ?? [], (num(e, 70) & 1) === 1);
        else if (t === 'CIRCLE') q = curve(...xy(e), num(e, 40), 0, Math.PI * 2);
        else if (t === 'ARC') { const a = (num(e, 50) * Math.PI) / 180, b = (num(e, 51) * Math.PI) / 180; q = curve(...xy(e), num(e, 40), a, (b - a + 4 * Math.PI) % (2 * Math.PI) || 2 * Math.PI); }
        else if (t === 'ELLIPSE') { const [cx, cy] = xy(e), [vx, vy] = xy(e, 1), r = num(e, 40), a = num(e, 41); let b = num(e, 42, Math.PI * 2); if (b < a) b += 2 * Math.PI; q = curve(0, 0, 1, a, b - a).map(([x, y]) => [cx + vx * x - vy * y * r, cy + vy * x + vx * y * r]); }
        else if (t === 'SOLID') { const v = [0, 1, 3, 2].map((i) => xy(e, i)); q = [...v, v[0]]; }
        else if (t === 'INSERT') { const b = blocks.get(str(e, 2)); if (!b) { left.add('a block that is missing'); continue; } const [dx, dy] = xy(e), sx = num(e, 41, 1) || 1, sy = num(e, 42, 1) || 1, a = (num(e, 50) * Math.PI) / 180, c = Math.cos(a), s = Math.sin(a); walk(b.list, ([px, py]) => { const x = (px - b.base[0]) * sx, y = (py - b.base[1]) * sy; return move([dx + x * c - y * s, dy + x * s + y * c]); }, deep + 1, layer); continue; }
        else { if (!['SEQEND', 'ATTRIB', 'ATTDEF', 'VIEWPORT'].includes(t)) left.add(({ TEXT: 'text', MTEXT: 'text', DIMENSION: 'measures', HATCH: 'hatching', SPLINE: 'free curves', '3DFACE': 'solids', '3DSOLID': 'solids', IMAGE: 'pictures', LEADER: 'arrows', MLINE: 'double lines' } as Record<string, string>)[t] ?? t.toLowerCase()); continue; }
        if (q.length < 2 || q.some((x) => !Number.isFinite(x[0]) || !Number.isFinite(x[1]))) continue; dots += q.length; if (dots > 600000) { left.add('everything after the first 600,000 points'); return; } out.push(q.map(move).map(([x, y]) => ({ x, y: -y }))); layers.push(layer);
      }
    };
    walk(name ? blocks.get(name)?.list ?? [] : model, (q) => q, 0, '0'); return { lines: out, layers, left: [...left].slice(0, 6) };
  };
  return { blocks: [...blocks].filter(([n, b]) => n && !n.startsWith('*') && b.list.length).map(([n]) => n), hasDrawing: model.length > 0, unit, lines };
}

/** A symbol as a piece of furniture. `mm` says how large one unit of the drawing is. */
export function pieceFrom(name: string, lines: Point[][], mm: number, key: string): Piece {
  const b = boxOf(lines.flat()); if (!lines.length || !(b.w * mm > 5) || !(b.h * mm > 5)) throw new NoCad('This symbol has no outline that could be drawn.');
  if (b.w * mm > 50000 || b.h * mm > 50000) throw new NoCad(`This symbol would be ${(b.w * mm / 1000).toFixed(1)} m wide. Choose another unit.`);
  const shapes = lines.slice(0, 3000).map((l) => ({ points: l.map((q): [number, number] => [Math.round(((q.x - b.x) / b.w) * 1e5) / 1e3, Math.round(((q.y - b.y) / b.h) * 1e5) / 1e3]), tone: 'line' as const }));
  return { key, name: name.slice(0, 60), group: 'My blocks', w: Math.round(b.w * mm), h: Math.round(b.h * mm), height: 720, front: 0, sides: 0, stands: 'free', words: '', shapes: [{ points: [[0, 0], [100, 0], [100, 100], [0, 100], [0, 0]], tone: 'paper' }, ...shapes] };
}
export { area };
