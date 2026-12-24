import { points } from './electric.ts';
import { type Look, type Mark, type Own, drawing, measures, ownLines } from './draw.ts';
import { type Plan, envelope } from './plan.ts';

/* The plan as a picture made of lines: for the cards on the screen, for a file, and for turning into dots. */
export const INK: Record<string, string> = { paper: '#ffffff', wall: '#4a4640', outer: '#262320', rail: '#a79f91', leaf: '#8a6442', glass: '#4f86a3', swing: '#b9a78f', open: '#b3aa9b', name: '#24302c', size: '#66716c', wood: '#ecdcbf', soft: '#dfe7e0', white: '#fffdf8', water: '#d8e6ec', green: '#a8c6a5', dark: '#55625f', metal: '#d8dcda', line: '#8d867b', measure: '#6f7a74', duct: '#d3ccbf', point: '#8c2f1b', wire: '#c98a76' };
const TINT: Record<string, string> = { living: '#fdf6ea', dining: '#fdf3e4', bed: '#f1f4fb', master: '#edf1fb', kitchen: '#fdf0ea', bath: '#e9f4f5', powder: '#e9f4f5', utility: '#eaf2f0', study: '#f3f1fa', pooja: '#fdf1dc', balcony: '#eef6ea', sitout: '#eef6ea', walk: '#f7f5f0', entry: '#f7f5f0', open: '#f2f6fa', meeting: '#f3f1fa', cabin: '#f1f4fb', reception: '#fdf6ea', waiting: '#fdf6ea' };
const esc = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`), f = (n: number) => String(Math.round(n * 10) / 10);

export function svg(p: Plan, look: Partial<Look> & { lines?: readonly Own[]; measures?: boolean; colours?: boolean; ink?: Record<string, string>; tint?: Record<string, string>; background?: string | null } = {}): string {
  const l: Look = { unit: 'ft', names: true, areas: false, sizes: false, furniture: true, floors: true, ...look }, c = { ...INK, ...look.ink }, tint = look.tint ?? TINT, e = envelope(p), m = look.measures ? 1150 : 160, box = [e.x - m, e.y - m, e.w + m + 260, e.h + m + 260];
  const all: Mark[] = [...drawing(p, l), ...(l.points ? points(p) : []), ...(look.measures ? measures(p, l.unit) : []), ...(look.lines ? ownLines(look.lines, l.unit) : [])], pts = (q: { x: number; y: number }[]) => q.map((a) => `${f(a.x)},${f(a.y)}`).join(' ');
  const out = all.map((k): string => {
    const [as, more] = k.as.split(' '); if (as === 'point' || as === 'wire') return k.t === 'text' ? `<text x="${f(k.at.x)}" y="${f(k.at.y)}" font-size="${f(k.size)}" font-weight="700" fill="${c.point}" text-anchor="middle" dominant-baseline="central">${esc(k.s)}</text>` : k.t === 'line' ? `<polyline points="${pts(k.points)}" fill="none" stroke="${as === 'wire' ? c.wire : c.point}" stroke-width="${as === 'wire' ? 9 : 13}"${as === 'wire' ? ' stroke-dasharray="70 55"' : ''}/>` : `<polygon points="${pts(k.points)}" fill="${more === 'dark' ? c.point : c.paper}" stroke="${c.point}" stroke-width="13"/>`;
    if (k.t === 'text') return `<text x="${f(k.at.x)}" y="${f(k.at.y)}"${k.turn ? ` transform="rotate(${k.turn} ${f(k.at.x)} ${f(k.at.y)})"` : ''} font-size="${f(k.size)}" font-weight="${as === 'name' ? 600 : 400}" fill="${as === 'name' ? c.name : as === 'size' ? c.size : c.measure}" text-anchor="middle" dominant-baseline="central"${as === 'measure' ? '' : ` stroke="${c.paper}" stroke-width="${f(k.size * 0.24)}" stroke-opacity=".8" paint-order="stroke"`}>${esc(k.s)}</text>`;
    if (k.t === 'fill') {
      const d = [k.points, ...(k.holes ?? [])].map((q) => `M${q.map((a) => `${f(a.x)} ${f(a.y)}`).join('L')}Z`).join('');
      const fill = as === 'piece' ? { wood: c.wood, soft: c.soft, paper: c.white, water: c.water, green: c.green, dark: c.dark, metal: c.metal }[more] ?? c.white : as === 'floor' ? (look.colours === false ? c.paper : tint[more] ?? c.paper) : as === 'hole' ? c.paper : as === 'wall' ? (more ? c.outer : c.wall) : as === 'rail' ? c.rail : as === 'duct' ? c.duct : c.leaf;
      return `<path d="${d}" fill="${fill}" fill-rule="evenodd"${as === 'piece' ? ` stroke="${c.line}" stroke-width="9"` : as === 'duct' ? ` stroke="${c.outer}" stroke-width="12"` : ''}/>`;
    }
    const pen: Record<string, [string, number]> = { piece: [c.line, 7], open: [c.open, 12], jamb: [c.wall, 14], frame: [c.wall, 14], glass: [c.glass, 28], swing: [c.swing, 11], measure: [c.measure, 9], tick: [c.measure, 16], lead: [c.open, 7] }, [col, w] = pen[as] ?? [c.wall, 12];
    return `<polyline points="${pts(k.points)}" fill="none" stroke="${col}" stroke-width="${w}"${as === 'open' ? ' stroke-dasharray="90 70"' : ''}/>`;
  });
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${box.map(f).join(' ')}" font-family="Helvetica, Arial, sans-serif" stroke-linejoin="round">${look.background === null ? '' : `<rect x="${f(box[0])}" y="${f(box[1])}" width="${f(box[2])}" height="${f(box[3])}" fill="${look.background ?? c.paper}"/>`}${out.join('')}</svg>`;
}
