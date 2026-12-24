import { dot, less, turn, unit } from '../engine/geometry.ts';
import { type Plan, ends, wallOf } from '../engine/plan.ts';
/** Which way an arrow key moves a wall (across it) or something in it (along it): 1, -1, or 0 when the key points the other way. */
export function changeWallDirection(p: Plan, id: string, x: number, y: number, along = false): number { const w = wallOf(p, id); if (!w) return 0; const d = unit(less(ends(p, w)[1], ends(p, w)[0])), v = along ? d : turn(d), s = dot(v, { x, y }); return Math.abs(s) < 0.4 ? 0 : Math.sign(s); }
