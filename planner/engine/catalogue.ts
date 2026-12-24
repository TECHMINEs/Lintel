import { type Point } from './geometry.ts';

/*
 * Furniture as a drawing sees it from above. Shapes are given in hundredths of the width and the depth, so that a piece can be made larger or smaller. The
 * back of every piece is at the top, where it stands against a wall. `front` and `sides` are the floor that has to stay free for it to be used, in
 * millimetres; where they come from stands in docs/ROOMWRIGHT.md.
 */
export type Tone = 'wood' | 'soft' | 'paper' | 'water' | 'green' | 'line' | 'dark' | 'metal';
export interface Shape { points: [number, number][]; tone: Tone }
export interface Piece { key: string; name: string; group: string; w: number; h: number; height: number; shapes: Shape[]; front: number; sides: number; stands: 'wall' | 'free' | 'corner'; words: string; /** An electrical point and no furniture. */ point?: Spot }
/** `up` is the usual height above the floor, or null for the ceiling. `lit` points are switched from the board of their room. */
export interface Spot { up: number | null; letters?: string; lit?: boolean }

const line = (...points: [number, number][]): Shape => ({ points, tone: 'line' });
const oval = (x: number, y: number, rx: number, ry: number, tone: Tone = 'paper'): Shape => ({ points: Array.from({ length: 29 }, (_, i) => [x + rx * Math.cos((i * Math.PI) / 14), y + ry * Math.sin((i * Math.PI) / 14)]), tone });
function box(x = 0, y = 0, w = 100, h = 100, tone: Tone = 'paper', r = 0): Shape {
  const at: [number, number][] = [], q = Math.min(r, w / 2, h / 2);
  for (let k = 0; k < 4; k++) { const cx = k === 1 || k === 2 ? x + w - q : x + q, cy = k >= 2 ? y + h - q : y + q; for (let j = 0; j <= (q ? 4 : 0); j++) { const t = ((k - 2 + j / 4) * Math.PI) / 2; at.push([cx + Math.cos(t) * q, cy + Math.sin(t) * q]); } }
  return { points: [...at, at[0]], tone };
}
const bed = (w: number, one = false): Shape[] => [box(0, 0, 100, 100, 'paper', 3), box(0, 0, 100, 5, 'wood', 1), box(6, 9, one ? 88 : 41, 17, 'paper', 4), ...(one ? [] : [box(53, 9, 41, 17, 'paper', 4)]), box(1, 30, 98, 69, 'water', 3), box(1, 29, 98, 9, 'soft', 2), line([1, 87], [99, 87]), ...(w > 9999 ? [line([0, 0], [0, 0])] : [])];
const chairs = (n: number, y: number, h: number, from = 0, to = 100): Shape[] => Array.from({ length: n }, (_, i) => box(from + ((to - from) * (i + 0.5)) / n - Math.min(9, (to - from) / n / 2.6), y, Math.min(18, (to - from) / n / 1.3), h, 'soft', 5));

const P: Record<string, Piece> = {};
const add = (key: string, group: string, name: string, w: number, h: number, height: number, front: number, sides: number, stands: Piece['stands'], words: string, ...shapes: Shape[]): void => { P[key] = { key, group, name, w, h, height, front, sides, stands, words, shapes }; };

add('king', 'Bedroom', 'King bed', 1880, 2050, 560, 600, 600, 'wall', 'king bed', ...bed(1880));
add('queen', 'Bedroom', 'Queen bed', 1580, 2050, 560, 600, 600, 'wall', 'queen bed, double bed, bed', ...bed(1580));
add('single', 'Bedroom', 'Single bed', 980, 2050, 520, 450, 0, 'wall', 'single bed', ...bed(980, true));
add('side', 'Bedroom', 'Bedside table', 450, 430, 480, 0, 0, 'wall', 'bedside table', box(0, 0, 100, 100, 'wood', 4), oval(50, 48, 26, 26), oval(50, 48, 9, 9));
add('wardrobe', 'Bedroom', 'Wardrobe', 1800, 600, 2100, 700, 0, 'wall', 'wardrobe, cupboard', box(0, 0, 100, 100, 'wood'), line([0, 88], [100, 88]), line([33.3, 0], [33.3, 100]), line([66.6, 0], [66.6, 100]), line([3, 35], [97, 35]));
add('dresser', 'Bedroom', 'Dressing table', 1000, 450, 760, 700, 0, 'wall', 'dressing table', box(0, 0, 100, 100, 'wood', 3), box(20, 4, 60, 10, 'water'), oval(50, 70, 17, 24, 'soft'));
add('sofa', 'Living', 'Sofa', 2120, 900, 780, 400, 0, 'wall', 'sofa', box(0, 0, 100, 100, 'soft', 6), ...[8, 36, 64].map((x) => box(x, 17, 28, 80, 'paper', 4)), box(0, 12, 9, 88, 'soft', 4), box(91, 12, 9, 88, 'soft', 4), box(7, 0, 86, 23, 'soft', 5));
add('sofa2', 'Living', 'Two-seater', 1500, 880, 780, 400, 0, 'wall', 'two-seater sofa', box(0, 0, 100, 100, 'soft', 6), ...[11, 50].map((x) => box(x, 17, 39, 80, 'paper', 4)), box(0, 12, 12, 88, 'soft', 4), box(88, 12, 12, 88, 'soft', 4), box(9, 0, 82, 23, 'soft', 5));
add('chair', 'Living', 'Lounge chair', 810, 800, 780, 400, 0, 'free', 'lounge chair, armchair', box(0, 0, 100, 100, 'soft', 18), box(14, 21, 72, 78, 'paper', 12), box(5, 0, 90, 24, 'soft', 10));
add('coffee', 'Living', 'Coffee table', 1080, 560, 420, 0, 0, 'free', 'coffee table', box(0, 0, 100, 100, 'wood', 21), oval(28, 50, 8, 15), oval(28, 50, 4, 8, 'green'));
add('tv', 'Living', 'TV unit', 1600, 385, 480, 0, 0, 'wall', 'TV unit', box(0, 0, 100, 100, 'wood', 3), box(8, 33, 84, 17, 'dark'), line([40, 50], [60, 50], [68, 75], [32, 75], [40, 50]));
add('bookshelf', 'Living', 'Bookshelf', 1200, 320, 1900, 600, 0, 'wall', 'bookshelf', box(0, 0, 100, 100, 'wood'), ...[12, 20, 27, 42, 50, 61, 72, 80, 88].map((x) => line([x, 10], [x, 90])));
add('swing', 'Living', 'Swing', 1500, 650, 1900, 700, 0, 'free', 'swing, jhoola', box(4, 22, 92, 56, 'wood', 8), line([0, 0], [0, 100]), line([100, 0], [100, 100]));
add('plant', 'Living', 'Plant', 490, 490, 1100, 0, 0, 'corner', 'plant', oval(50, 50, 36, 36, 'wood'), ...Array.from({ length: 9 }, (_, k): Shape => { const a = (2 * Math.PI * k) / 9; return { points: ([[0, 0], [10, 12], [26, 14], [41, 8], [50, 0], [43, -8], [22, -13], [8, -10], [0, 0]] as [number, number][]).map(([x, y]) => [50 + x * Math.cos(a) - y * Math.sin(a), 50 + x * Math.sin(a) + y * Math.cos(a)]), tone: 'green' }; }), oval(50, 50, 7, 7, 'green'));
add('dining', 'Dining', 'Table for four', 1950, 1620, 750, 300, 300, 'free', 'dining table for four', ...[21, 55].flatMap((x) => [box(x, 0, 24, 30, 'soft', 6), box(x, 70, 24, 30, 'soft', 6)]), box(16, 23, 68, 54, 'wood', 5), oval(50, 50, 6, 7));
add('diningwall', 'Dining', 'Table for four at a wall', 1800, 1200, 750, 300, 300, 'wall', 'dining table for four at a wall', box(0, 14, 24, 36, 'soft', 6), box(76, 14, 24, 36, 'soft', 6), ...[22, 54].map((x) => box(x, 60, 24, 40, 'soft', 6)), box(16, 0, 68, 64, 'wood', 5), oval(50, 32, 6, 8));
add('dining6', 'Dining', 'Table for six', 1950, 1800, 750, 300, 300, 'free', 'dining table for six', ...chairs(3, 0, 27, 6, 94), ...chairs(3, 73, 27, 6, 94), box(3, 22, 94, 56, 'wood', 4), oval(50, 50, 5, 6));
add('dining8', 'Dining', 'Table for eight', 2900, 1800, 750, 300, 300, 'free', 'dining table for eight', ...chairs(3, 0, 27, 16, 84), ...chairs(3, 73, 27, 16, 84), box(0, 38, 15, 24, 'soft', 5), box(85, 38, 15, 24, 'soft', 5), box(10, 22, 80, 56, 'wood', 4), oval(50, 50, 4, 6));
add('round', 'Dining', 'Round table', 1700, 1700, 750, 300, 300, 'free', 'round table', ...[0, 90, 180, 270].map((a) => { const r = (a * Math.PI) / 180; return oval(50 + 37 * Math.cos(r), 50 + 37 * Math.sin(r), 13, 13, 'soft'); }), oval(50, 50, 31, 31, 'wood'));
add('crockery', 'Dining', 'Crockery unit', 1200, 400, 1900, 600, 0, 'wall', 'crockery unit', box(0, 0, 100, 100, 'wood'), line([50, 0], [50, 100]), line([0, 85], [100, 85]));
add('counter', 'Kitchen', 'Kitchen counter', 2400, 600, 860, 900, 0, 'wall', 'kitchen counter with sink and hob', box(0, 0, 100, 100, 'paper'), box(5, 14, 24, 70, 'metal', 6), oval(17, 50, 1.6, 6), box(66, 10, 29, 78, 'dark', 3), ...[73, 87].flatMap((x) => [oval(x, 31, 4, 14, 'metal'), oval(x, 69, 4, 14, 'metal')]));
add('worktop', 'Kitchen', 'Worktop', 1800, 600, 860, 900, 0, 'wall', 'worktop', box(0, 0, 100, 100, 'paper'), line([0, 90], [100, 90]));
add('island', 'Kitchen', 'Island', 1500, 800, 900, 900, 600, 'free', 'kitchen island', box(0, 0, 100, 100, 'wood', 3), line([0, 75], [100, 75]));
add('fridge', 'Kitchen', 'Fridge', 750, 720, 1750, 900, 0, 'wall', 'fridge', box(0, 0, 100, 98, 'metal', 5), line([0, 85], [100, 85]), line([50, 85], [50, 98]));
add('washer', 'Kitchen', 'Washing machine', 600, 620, 860, 800, 0, 'wall', 'washing machine', box(0, 0, 100, 100, 'metal', 5), oval(50, 55, 32, 31, 'water'), line([0, 14], [100, 14]));
add('wc', 'Bathroom', 'Toilet', 380, 690, 740, 550, 200, 'wall', 'toilet', oval(50, 58, 45, 42), oval(50, 61, 33, 31, 'water'), box(0, 0, 100, 29, 'paper', 5), oval(50, 14, 7, 4));
add('sink', 'Bathroom', 'Basin', 600, 460, 850, 600, 0, 'wall', 'basin', box(0, 0, 100, 100, 'paper', 6), oval(50, 55, 39, 36, 'water'), oval(50, 55, 5, 7), box(46, 6, 8, 20, 'metal'));
add('shower', 'Bathroom', 'Shower', 900, 900, 60, 500, 0, 'corner', 'shower', box(0, 0, 100, 100, 'water'), line([0, 0], [100, 100]), line([0, 100], [100, 0]), oval(50, 50, 5, 5));
add('tub', 'Bathroom', 'Bathtub', 1660, 760, 560, 600, 0, 'wall', 'bathtub', box(0, 0, 100, 100), box(4, 8, 92, 84, 'water', 24), oval(14, 50, 3, 6));
add('desk', 'Office', 'Desk and chair', 1300, 1110, 750, 0, 0, 'wall', 'desk', box(29, 53, 42, 47, 'soft', 10), box(29, 91, 42, 9, 'soft', 4), box(0, 0, 100, 59, 'wood', 2), box(29, 6, 42, 6, 'dark'), box(34, 25, 32, 10));
add('execdesk', 'Office', 'Desk with two visitors', 1700, 2300, 750, 0, 0, 'free', 'executive desk', box(36, 0, 28, 24, 'soft', 8), box(0, 26, 100, 34, 'wood', 2), box(38, 30, 24, 4, 'dark'), box(14, 70, 28, 24, 'soft', 8), box(58, 70, 28, 24, 'soft', 8));
add('bench2', 'Office', 'Two workstations', 1400, 2500, 1150, 0, 300, 'free', 'two workstations', box(32, 0, 36, 22, 'soft', 8), box(0, 21, 100, 28, 'wood', 1), box(0, 51, 100, 28, 'wood', 1), box(0, 49, 100, 2, 'dark'), box(34, 40, 32, 4, 'dark'), box(34, 56, 32, 4, 'dark'), box(32, 78, 36, 22, 'soft', 8));
add('meet', 'Office', 'Meeting table for six', 2600, 2300, 750, 200, 200, 'free', 'meeting table for six', ...chairs(3, 0, 22, 10, 90), ...chairs(3, 78, 22, 10, 90), box(4, 24, 92, 52, 'wood', 6));
add('meet8', 'Office', 'Meeting table for ten', 3800, 2400, 750, 200, 200, 'free', 'meeting table for ten', ...chairs(4, 0, 21, 14, 86), ...chairs(4, 79, 21, 14, 86), box(0, 40, 11, 20, 'soft', 5), box(89, 40, 11, 20, 'soft', 5), box(9, 24, 82, 52, 'wood', 6));
add('front', 'Office', 'Reception desk', 2000, 1400, 1100, 900, 0, 'free', 'reception desk', box(36, 0, 28, 38, 'soft', 8), box(0, 46, 100, 34, 'wood', 2), box(0, 80, 100, 20, 'paper', 2), box(40, 50, 20, 6, 'dark'));
add('seats', 'Office', 'Three waiting seats', 1700, 650, 780, 500, 0, 'wall', 'waiting chairs', ...[0, 34, 68].map((x) => box(x, 0, 32, 100, 'soft', 8)), ...[0, 34, 68].map((x) => box(x, 0, 32, 20, 'soft', 5)));
add('cabinet', 'Office', 'Filing cabinet', 900, 450, 1200, 700, 0, 'wall', 'filing cabinet', box(0, 0, 100, 100, 'metal'), line([0, 88], [100, 88]), line([50, 0], [50, 100]));
add('rack', 'Office', 'Rack', 1200, 450, 2000, 700, 0, 'wall', 'storage rack', box(0, 0, 100, 100, 'metal'), line([0, 0], [100, 100]), line([0, 100], [100, 0]));
add('couch', 'Clinic and shop', 'Examination couch', 700, 1950, 750, 600, 600, 'wall', 'examination couch', box(0, 0, 100, 100, 'paper', 5), box(8, 3, 84, 16, 'water', 5), line([0, 24], [100, 24]));
add('till', 'Clinic and shop', 'Billing counter', 1500, 1200, 1000, 900, 0, 'free', 'billing counter', box(34, 0, 32, 38, 'soft', 8), box(0, 48, 100, 52, 'wood', 2), box(38, 58, 24, 16, 'dark'));
add('gondola', 'Clinic and shop', 'Display shelf', 1200, 900, 1400, 900, 0, 'free', 'display shelf', box(0, 0, 100, 100, 'wood'), line([0, 50], [100, 50]), ...[25, 50, 75].map((x) => line([x, 0], [x, 100])));
add('wallshelf', 'Clinic and shop', 'Wall display', 1200, 400, 2100, 900, 0, 'wall', 'wall display', box(0, 0, 100, 100, 'wood'), line([0, 70], [100, 70]), ...[33, 66].map((x) => line([x, 0], [x, 100])));
add('mandir', 'Other', 'Pooja unit', 900, 450, 1500, 800, 0, 'wall', 'pooja unit', box(0, 0, 100, 100, 'wood', 3), box(28, 12, 44, 50, 'paper'), oval(50, 80, 8, 12, 'soft'));
add('car', 'Other', 'Car', 1850, 4250, 1450, 600, 600, 'free', 'car', box(0, 0, 100, 100, 'metal', 15), box(7, 23, 86, 55, 'water', 5), box(10, 35, 80, 34, 'paper', 3), line([7, 28], [10, 35], [10, 69], [7, 74]), line([93, 28], [90, 35], [90, 69], [93, 74]));
add('treadmill', 'Other', 'Treadmill', 800, 1800, 1300, 600, 300, 'free', 'treadmill', box(0, 0, 100, 100, 'metal', 6), box(14, 20, 72, 76, 'dark', 3));
add('lift', 'Other', 'Lift', 1500, 1500, 2300, 0, 0, 'free', 'lift', box(0, 0, 100, 100, 'metal'), line([0, 0], [100, 100]), line([0, 100], [100, 0]));
add('stairs', 'Other', 'Stairs', 2200, 4200, 1500, 0, 0, 'free', 'stairs', box(0, 0, 100, 100, 'paper'), line([49, 22], [49, 100]), line([51, 22], [51, 100]), ...Array.from({ length: 10 }, (_, i): Shape => line([0, 22 + i * 7.8], [49, 22 + i * 7.8])), ...Array.from({ length: 10 }, (_, i): Shape => line([51, 22 + i * 7.8], [100, 22 + i * 7.8])), line([25, 96], [25, 11], [75, 11], [75, 90]), line([70, 84], [75, 90], [80, 84]));
add('rect', 'Other', 'Rectangle', 900, 600, 720, 0, 0, 'free', 'rectangle', box(0, 0, 100, 100, 'paper'));
add('circle', 'Other', 'Circle', 650, 650, 720, 0, 0, 'free', 'circle', oval(50, 50, 50, 50));
add('partition', 'Other', 'Partition', 1800, 100, 1800, 0, 0, 'free', 'partition', box(0, 0, 100, 100, 'dark'));

// Electrical points. The signs are simple ones that most drawings here use, and every sheet explains them, because no two offices draw them alike.
const spot = (key: string, name: string, w: number, h: number, up: number | null, words: string, more: Omit<Spot, 'up'>, ...shapes: Shape[]) => { P[key] = { key, group: ELECTRICAL, name, w, h, height: 100, front: 0, sides: 0, stands: up === null ? 'free' : 'wall', words, shapes, point: { up, ...more } }; };
export const ELECTRICAL = 'Electrical points';
const half = (tone: Tone): Shape => ({ points: [...Array.from({ length: 15 }, (_, i): [number, number] => [50 - 50 * Math.cos((i * Math.PI) / 14), 100 * Math.sin((i * Math.PI) / 14)]), [0, 0]], tone }), ring = (r: number): Shape => ({ ...oval(50, 50, r, r), tone: 'line' });
spot('e-light', 'Ceiling light', 300, 300, null, 'ceiling light, lamp, bulb', { lit: true }, oval(50, 50, 50, 50), line([15, 15], [85, 85]), line([15, 85], [85, 15]));
spot('e-down', 'Downlight', 190, 190, null, 'downlight, spot, cob', { lit: true }, oval(50, 50, 50, 50), oval(50, 50, 20, 20, 'dark'));
spot('e-strip', 'Strip light', 1200, 90, null, 'strip light, tube light, led profile, cove', { lit: true }, box(), line([0, 50], [100, 50]));
spot('e-wall', 'Wall light', 260, 170, 1900, 'wall light, mirror light, picture light', { lit: true }, half('paper'), line([50, 0], [50, 100]), line([50, 0], [16, 70]), line([50, 0], [84, 70]));
spot('e-fan', 'Ceiling fan', 1200, 1200, null, 'ceiling fan', { lit: true }, ring(50), ...[90, 210, 330].map((a): Shape => { const r = (a * Math.PI) / 180, at = (d: number, off: number): [number, number] => [50 + Math.cos(r) * d - Math.sin(r) * off, 50 + Math.sin(r) * d + Math.cos(r) * off]; return { points: [at(8, 2), at(46, 6), at(48, 0), at(46, -6), at(8, -2), at(8, 2)], tone: 'paper' }; }), oval(50, 50, 8, 8, 'dark'));
spot('e-exhaust', 'Exhaust fan', 300, 170, 2300, 'exhaust fan', { lit: true }, box(), line([0, 0], [100, 100]), line([0, 100], [100, 0]));
spot('e-switch', 'Switchboard', 260, 90, 1200, 'switchboard, switches', {}, box(0, 0, 100, 100, 'dark'));
spot('e-6a', 'Socket, 6 A', 230, 150, 300, 'socket 6a, plug, 5 amp', {}, half('paper'), line([50, 0], [50, 100]));
spot('e-16a', 'Socket, 16 A', 230, 150, 300, 'socket 16a, power socket, 15 amp', {}, half('dark'));
spot('e-floor', 'Floor box', 260, 260, null, 'floor box, floor socket', { letters: 'F' }, box());
spot('e-ac', 'Point for air conditioner', 800, 210, 2200, 'air conditioner, ac, split', { letters: 'AC' }, box());
spot('e-geyser', 'Water heater', 340, 340, 2000, 'geyser, water heater', { letters: 'WH' }, oval(50, 50, 50, 50));
spot('e-tv', 'TV point', 270, 190, 1000, 'tv, television', { letters: 'TV' }, box());
spot('e-data', 'Data point', 250, 190, 300, 'data, lan, network, internet, telephone, wifi', { letters: 'D' }, box());
spot('e-bell', 'Bell', 220, 220, 1200, 'door bell', { letters: 'B' }, oval(50, 50, 50, 50));
spot('e-db', 'Distribution board', 420, 130, 1700, 'distribution board, db, mcb, main board', {}, box(), { points: [[0, 0], [100, 0], [0, 100], [0, 0]], tone: 'dark' });

export const PIECES: Readonly<Record<string, Piece>> = P;
/** Whether something on the plan is an electrical point and no furniture. */
export const isPoint = (i: { key: string }): boolean => Object.hasOwn(P, i.key) && !!P[i.key].point;
export const pieceOf = (key: string, own: Piece[] = []): Piece => own.find((p) => p.key === key) ?? (Object.hasOwn(P, key) ? P[key] : P.rect);
/** A shape of a piece on the plan, in millimetres. */
export function shapeAt(s: Shape, i: { x: number; y: number; w: number; h: number; a: number; flip: boolean }): Point[] {
  const r = (i.a * Math.PI) / 180, c = Math.cos(r), d = Math.sin(r);
  return s.points.map(([u, v]) => { const x = ((u - 50) / 100) * i.w * (i.flip ? -1 : 1), y = ((v - 50) / 100) * i.h; return { x: i.x + x * c - y * d, y: i.y + x * d + y * c }; });
}
