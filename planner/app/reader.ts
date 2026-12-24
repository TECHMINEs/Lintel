// @ts-expect-error The reader's own helper is put into the same file, so that nothing has to be loaded from anywhere.
import * as worker from 'pdfjs-dist/build/pdf.worker.mjs';
import { OPS, getDocument, GlobalWorkerOptions } from 'pdfjs-dist';

/*
 * Reads a PDF on this computer: a picture of the page to draw over, its lines to find walls in, and what is written on it, such as the scale. Nothing in the
 * file is run, and nothing leaves the computer.
 */
(globalThis as Record<string, unknown>).pdfjsWorker = worker; GlobalWorkerOptions.workerSrc = 'none';
export interface Stroke { points: [number, number][]; fill: boolean; dark: number; width: number; curve: boolean }
export interface PageRead { image: string; w: number; h: number; /** Dots of the picture for one point of the paper. */ k: number; strokes: Stroke[]; words: { s: string; x: number; y: number; size: number }[] }
export interface Read { pages: number; page(n: number): Promise<PageRead>; close(): void }

export async function openPDF(data: Uint8Array): Promise<Read> {
  // Drawn as for a printer, it doesn’t wait for the screen, which stands still in a tab that nobody looks at.
  const doc = await getDocument({ data, isEvalSupported: false, disableFontFace: false, useSystemFonts: true, stopAtErrors: false, verbosity: 0 } as Parameters<typeof getDocument>[0]).promise;
  return {
    pages: doc.numPages, close: () => void doc.loadingTask.destroy(),
    async page(n) {
      const page = await doc.getPage(n), one = page.getViewport({ scale: 1 }), k = Math.min(4, 2600 / Math.max(one.width, one.height)), view = page.getViewport({ scale: k }), canvas = document.createElement('canvas'); canvas.width = Math.ceil(view.width); canvas.height = Math.ceil(view.height);
      const g = canvas.getContext('2d', { alpha: false })!; g.fillStyle = '#fff'; g.fillRect(0, 0, canvas.width, canvas.height); await page.render({ canvasContext: g, viewport: view, canvas, intent: 'print' } as Parameters<typeof page.render>[0]).promise;
      const list = await page.getOperatorList(), strokes: Stroke[] = [], base = view.transform as number[]; let m = base, stroke = 0, fill = 0, width = 1; const stack: [number[], number, number, number][] = [];
      const mul = (a: number[], b: number[]) => [a[0] * b[0] + a[2] * b[1], a[1] * b[0] + a[3] * b[1], a[0] * b[2] + a[2] * b[3], a[1] * b[2] + a[3] * b[3], a[0] * b[4] + a[2] * b[5] + a[4], a[1] * b[4] + a[3] * b[5] + a[5]], at = (x: number, y: number): [number, number] => [m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]];
      const dark = (c: unknown): number => { const s = String(c); if (!/^#[0-9a-f]{6}$/i.test(s)) return 0.5; const [r, g1, b] = [1, 3, 5].map((i) => parseInt(s.slice(i, i + 2), 16) / 255); return 1 - (0.3 * r + 0.59 * g1 + 0.11 * b); };
      for (let i = 0; i < list.fnArray.length && strokes.length < 60000; i++) {
        const op = list.fnArray[i], a = list.argsArray[i] as unknown[];
        if (op === OPS.save) stack.push([m, stroke, fill, width]); else if (op === OPS.restore) { const s = stack.pop(); if (s) [m, stroke, fill, width] = s; }
        else if (op === OPS.transform) m = mul(m, a as number[]); else if (op === OPS.setLineWidth) width = Number(a[0]);
        else if (op === OPS.paintFormXObjectBegin) { stack.push([m, stroke, fill, width]); if (Array.isArray(a[0]) || a[0] instanceof Float32Array) m = mul(m, Array.from(a[0] as number[])); } else if (op === OPS.paintFormXObjectEnd) { const s = stack.pop(); if (s) [m, stroke, fill, width] = s; }
        else if (op === OPS.setStrokeRGBColor) stroke = dark(a[0]); else if (op === OPS.setFillRGBColor) fill = dark(a[0]);
        else if (op === OPS.constructPath) {
          const how = a[0] as number, data = (a[1] as (Float32Array | null)[])[0]; if (!data) continue; const filled = [OPS.fill, OPS.eoFill, OPS.fillStroke, OPS.eoFillStroke, OPS.closeFillStroke, OPS.closeEOFillStroke].includes(how), drawn = [OPS.stroke, OPS.closeStroke, OPS.fillStroke, OPS.eoFillStroke, OPS.closeFillStroke, OPS.closeEOFillStroke].includes(how); if (!filled && !drawn) continue;
          const thick = width * Math.hypot(m[0], m[1]); let line: [number, number][] = [], curve = false, x = 0, y = 0, sx = 0, sy = 0; const put = () => { if (line.length > 1) strokes.push({ points: line, fill: filled, dark: filled ? fill : stroke, width: drawn ? thick : 0, curve }); line = []; curve = false; };
          for (let j = 0; j < data.length;) { const o = data[j++]; if (o === 0) { put(); x = sx = data[j++]; y = sy = data[j++]; line = [at(x, y)]; } else if (o === 1) { x = data[j++]; y = data[j++]; line.push(at(x, y)); } else if (o === 2) { const [a1, b1, a2, b2, a3, b3] = [data[j], data[j + 1], data[j + 2], data[j + 3], data[j + 4], data[j + 5]]; j += 6; for (let q = 1; q <= 8; q++) { const t = q / 8, u = 1 - t; line.push(at(u * u * u * x + 3 * u * u * t * a1 + 3 * u * t * t * a2 + t * t * t * a3, u * u * u * y + 3 * u * u * t * b1 + 3 * u * t * t * b2 + t * t * t * b3)); } curve = true; x = a3; y = b3; } else if (o === 3) { const [a1, b1, a2, b2] = [data[j], data[j + 1], data[j + 2], data[j + 3]]; j += 4; for (let q = 1; q <= 6; q++) { const t = q / 6, u = 1 - t; line.push(at(u * u * x + 2 * u * t * a1 + t * t * a2, u * u * y + 2 * u * t * b1 + t * t * b2)); } curve = true; x = a2; y = b2; } else if (o === 4) { line.push(at(sx, sy)); x = sx; y = sy; } else break; } put();
        }
      }
      const words = ((await page.getTextContent()).items as { str?: string; transform: number[]; height: number }[]).filter((t) => t.str?.trim()).slice(0, 5000).map((t) => { const q = mul(base, t.transform); return { s: t.str!.trim(), x: q[4], y: q[5], size: Math.hypot(q[2], q[3]) }; });
      return { image: canvas.toDataURL('image/png'), w: canvas.width, h: canvas.height, k, strokes, words };
    },
  };
}
