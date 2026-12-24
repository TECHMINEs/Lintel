/* Lengths as people type and read them. Everything is kept in millimetres. */
export type Unit = 'ft' | 'm' | 'mm';

const FRACTION = ['', '¼', '½', '¾'];
/** 12'-4½" or 3.76 m. Feet are shown to a quarter of an inch, metres to a centimetre. */
export function lengthText(mm: number, unit: Unit): string {
  if (unit === 'mm') return String(Math.round(mm));
  if (unit === 'm') return `${(Math.round(mm / 10) / 100).toFixed(2)} m`;
  const q = Math.round((mm / 25.4) * 4), f = Math.floor(q / 48), i = Math.floor((q % 48) / 4);
  return `${f}'-${i}${FRACTION[q % 4]}"`;
}
export function areaText(mm2: number, unit: Unit): string { return unit === 'ft' ? `${Math.round(mm2 / 92903.04).toLocaleString('en-IN')} sq ft` : `${(mm2 / 1e6).toFixed(1)} m²`; }

/** Reads 12', 12' 6", 12'-6½", 12.5 ft, 3.6 m, 360 cm, 3600 mm, or a bare number in the unit that is chosen. Nothing is guessed: what isn’t clear comes back empty. */
export function readLength(raw: string, unit: Unit): number | null {
  const s = raw.trim().toLowerCase().replace(/[’‘′`]/g, "'").replace(/[”“″]|''/g, '"').replace(/,/g, '.').replace(/¼/g, '.25').replace(/½/g, '.5').replace(/¾/g, '.75').replace(/(\d) \.(\d)/g, '$1.$2');
  if (!s) return null;
  const n = (x: string | undefined): number => (x === undefined || x === '' ? 0 : Number(x)), N = '(\\d+(?:\\.\\d+)?|\\.\\d+)', whole = (re: string) => s.match(new RegExp(`^${re}$`));
  let m = whole(`${N} ?(?:'|ft|feet|foot)(?: ?-? ?${N} ?(?:"|in|inch(?:es)?)?)?(?: (\\d+)\\/(\\d+) ?(?:"|in)?)?`);
  if (m) { const i = n(m[2]) + (m[3] ? n(m[3]) / n(m[4]) : 0); return i >= 12 && m[2] ? null : (n(m[1]) * 12 + i) * 25.4; }
  m = whole(`${N} ?(?:"|in|inch(?:es)?)`); if (m) return n(m[1]) * 25.4;
  m = whole(`${N} ?(mm|cm|m|met(?:er|re)s?)`); if (m) return n(m[1]) * (m[2] === 'mm' ? 1 : m[2] === 'cm' ? 10 : 1000);
  m = whole(N); if (m) return n(m[1]) * (unit === 'ft' ? 304.8 : unit === 'm' ? 1000 : 1);
  return null;
}

/** A length in a sentence, where a quarter of an inch says nothing: 2'-0", 60 cm, 1.2 m. */
export function roughly(mm: number, unit: Unit): string { if (unit === 'mm') return `${Math.round(mm)} mm`; if (unit === 'm') return mm < 1000 ? `${Math.round(mm / 10)} cm` : `${(Math.round(mm / 50) / 20).toFixed(2).replace(/0$/, '')} m`; const i = Math.round(mm / 25.4); return i < 24 && i % 12 ? `${i} in` : `${Math.floor(i / 12)}'-${i % 12}"`; }
/** A floor in a sentence, from square metres. */
export const floorText = (m2: number, unit: Unit): string => (unit === 'ft' ? `${Math.round(m2 * 10.7639).toLocaleString('en-IN')} sq ft` : `${m2 < 10 ? m2.toFixed(1).replace(/\.0$/, '') : Math.round(m2)} m²`);

/** The size that is usual in this unit: steps of three inches for doors and windows in feet, and as it is in metres. 900 mm become 3'-0", 2100 mm become 7'-0". */
export const nominal = (mm: number, unit: Unit): number => (unit === 'ft' ? Math.round(mm / 76.2 - 0.05) * 76.2 : mm);
