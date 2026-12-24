import type { Point } from './geometry.ts';
import { type Ink, type Page, widthOf } from './paper.ts';

/*
 * Writes a PDF by itself: lines, shapes and the letters that every reader has built in. One unit of the paper is one millimetre, so the scale of a drawing
 * is exact. Letters that Helvetica doesn’t have, such as Hindi, come in as pictures from `paint`, which the page of the browser provides.
 */
export interface Painted { w: number; h: number; rgb: Uint8Array; alpha: Uint8Array; /** The size of the picture in millimetres, and how far its base line lies above its lower edge. */ mm: [number, number]; base: number }
export type Paint = (s: string, size: number, bold: boolean, color: string) => Painted | null;

const WIN: Record<string, number> = { '€': 128, '‚': 130, 'ƒ': 131, '„': 132, '…': 133, '†': 134, '‡': 135, '‰': 137, '‘': 145, '’': 146, '“': 147, '”': 148, '•': 149, '–': 150, '—': 151, '™': 153 };
const code = (c: string): number | null => { const n = c.codePointAt(0)!; return (n >= 32 && n < 127) || (n >= 160 && n < 256) ? n : WIN[c] ?? null; };
const bytes = (s: string): Uint8Array => { const b = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) b[i] = s.charCodeAt(i) & 255; return b; };
const n = (x: number): string => String(Math.round(x * 1000) / 1000);

export function writePDF(pages: Page[], about: { title: string; by: string }, paint: Paint | null = null): Uint8Array {
  const objects: (string | Uint8Array[])[] = [], add = (o: string | Uint8Array[]): number => { objects.push(o); return objects.length; }, K = 72 / 25.4;
  const catalog = add(''), tree = add(''), plain = add('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>'), bold = add('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>'), kids: number[] = [];
  const colour = (c: string): string => [1, 3, 5].map((i) => n(parseInt(c.slice(i, i + 2), 16) / 255)).join(' ');
  const literal = (s: string): string => { let t = ''; for (const c of s) { const k = code(c) ?? 63; t += k === 40 || k === 41 || k === 92 ? `\\${String.fromCharCode(k)}` : String.fromCharCode(k); } return `(${t})`; };
  for (const p of pages) {
    const out: string[] = [`${n(K)} 0 0 ${n(-K)} 0 ${n(p.h * K)} cm 1 J 1 j`], images: [string, number][] = [];
    const path = (q: Point[], close: boolean) => { out.push(q.map((a, i) => `${n(a.x)} ${n(a.y)} ${i ? 'l' : 'm'}`).join(' ') + (close ? ' h' : '')); };
    for (const k of p.ink) ink(k);
    function ink(k: Ink): void {
      if (k.t === 'fill') { path(k.points!, true); for (const h of k.holes ?? []) path(h, true); out.push(`${colour(k.fill!)} rg${k.color ? ` ${colour(k.color)} RG ${n(k.width ?? 0.15)} w [] 0 d` : ''}`); out.push(k.color ? 'B*' : 'f*'); out.splice(out.length - 2 - 1 - (k.holes?.length ?? 0), 0); const op = out.pop()!, set = out.pop()!; const shapes = out.splice(out.length - 1 - (k.holes?.length ?? 0)); out.push(set, ...shapes, op); return; }
      if (k.t === 'line') { out.push(`${colour(k.color ?? '#000000')} RG ${n(k.width ?? 0.15)} w ${k.dash ? `[${k.dash.map(n).join(' ')}] 0 d` : '[] 0 d'}`); path(k.points!, false); out.push('S'); return; }
      if (k.t === 'round') { const r = k.r!, { x, y } = k.at!, c = 0.5523 * r; out.push(`${colour(k.color ?? '#000000')} RG${k.fill ? ` ${colour(k.fill)} rg` : ''} ${n(k.width ?? 0.15)} w [] 0 d ${n(x + r)} ${n(y)} m ${n(x + r)} ${n(y + c)} ${n(x + c)} ${n(y + r)} ${n(x)} ${n(y + r)} c ${n(x - c)} ${n(y + r)} ${n(x - r)} ${n(y + c)} ${n(x - r)} ${n(y)} c ${n(x - r)} ${n(y - c)} ${n(x - c)} ${n(y - r)} ${n(x)} ${n(y - r)} c ${n(x + c)} ${n(y - r)} ${n(x + r)} ${n(y - c)} ${n(x + r)} ${n(y)} c ${k.fill ? 'B' : 'S'}`); return; }
      const s = k.s ?? '', size = k.size ?? 3, a = ((k.turn ?? 0) * Math.PI) / 180, c = Math.cos(a), d = Math.sin(a), strange = [...s].some((x) => code(x) === null), pic = strange && paint ? paint(s, size, !!k.bold, k.color ?? '#000000') : null, wide = pic ? pic.mm[0] : widthOf(s, size, !!k.bold), shift = k.align === 'center' ? -wide / 2 : k.align === 'right' ? -wide : 0, low = size * 0.35;
      if (pic) { const mask = add([bytes(`<< /Type /XObject /Subtype /Image /Width ${pic.w} /Height ${pic.h} /ColorSpace /DeviceGray /BitsPerComponent 8 /Length ${pic.alpha.length} >>\nstream\n`), pic.alpha, bytes('\nendstream')]), im = add([bytes(`<< /Type /XObject /Subtype /Image /Width ${pic.w} /Height ${pic.h} /ColorSpace /DeviceRGB /BitsPerComponent 8 /SMask ${mask} 0 R /Length ${pic.rgb.length} >>\nstream\n`), pic.rgb, bytes('\nendstream')]), name = `I${im}`; images.push([name, im]); const ox = shift, oy = low + pic.base; out.push(`q ${n(c)} ${n(d)} ${n(-d)} ${n(c)} ${n(k.at!.x)} ${n(k.at!.y)} cm ${n(pic.mm[0])} 0 0 ${n(-pic.mm[1])} ${n(ox)} ${n(oy)} cm /${name} Do Q`); return; }
      out.push(`BT /${k.bold ? 'B' : 'F'} ${n(size)} Tf ${colour(k.color ?? '#000000')} rg ${n(c)} ${n(d)} ${n(d)} ${n(-c)} ${n(k.at!.x + c * shift - d * low)} ${n(k.at!.y + d * shift + c * low)} Tm ${literal(s)} Tj ET`);
    }
    const body = bytes(out.join('\n')), stream = add([bytes(`<< /Length ${body.length} >>\nstream\n`), body, bytes('\nendstream')]);
    kids.push(add(`<< /Type /Page /Parent ${tree} 0 R /MediaBox [0 0 ${n(p.w * K)} ${n(p.h * K)}] /Resources << /Font << /F ${plain} 0 R /B ${bold} 0 R >>${images.length ? ` /XObject << ${images.map(([a, b]) => `/${a} ${b} 0 R`).join(' ')} >>` : ''} >> /Contents ${stream} 0 R >>`));
  }
  const wide = (s: string): string => `<FEFF${[...s].flatMap((c) => { const x: string[] = []; for (let i = 0; i < c.length; i++) x.push(c.charCodeAt(i).toString(16).padStart(4, '0')); return x; }).join('')}>`, info = add(`<< /Title ${wide(about.title)}${about.by ? ` /Author ${wide(about.by)}` : ''} /Creator ${wide('Roomwright')} >>`);
  // Readers are told to print it as large as it is.
  objects[catalog - 1] = `<< /Type /Catalog /Pages ${tree} 0 R /ViewerPreferences << /PrintScaling /None /DisplayDocTitle true >> >>`; objects[tree - 1] = `<< /Type /Pages /Kids [${kids.map((k) => `${k} 0 R`).join(' ')}] /Count ${kids.length} >>`;
  const parts: Uint8Array[] = [bytes('%PDF-1.5\n%\xE2\xE3\xCF\xD3\n')], at: number[] = []; let length = parts[0].length; const push = (b: Uint8Array) => { parts.push(b); length += b.length; };
  objects.forEach((o, i) => { at.push(length); push(bytes(`${i + 1} 0 obj\n`)); if (typeof o === 'string') push(bytes(o)); else o.forEach(push); push(bytes('\nendobj\n')); });
  const start = length; push(bytes(`xref\n0 ${objects.length + 1}\n0000000000 65535 f \n${at.map((x) => `${String(x).padStart(10, '0')} 00000 n \n`).join('')}trailer\n<< /Size ${objects.length + 1} /Root ${catalog} 0 R /Info ${info} 0 R >>\nstartxref\n${start}\n%%EOF\n`));
  const all = new Uint8Array(length); let o = 0; for (const b of parts) { all.set(b, o); o += b.length; } return all;
}
