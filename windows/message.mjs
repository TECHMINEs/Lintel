// What Storey's page may ask of the app around it. The page is part of the app, and still nothing is taken on trust: whatever isn't exactly one
// of these is dropped. The Mac app has the same rules in mac/Sources/StoreyCore/PageMessage.swift.
export const KINDS = new Set(['storey', 'pdf', 'xlsx', 'dxf', 'svg', 'png', 'glb', 'html']);
const MOST = 280_000_000;
export const kindOf = (name) => /\.([a-z0-9]+)$/i.exec(name)?.[1].toLowerCase() ?? '';

/** @returns {null | { do: 'open' } | { do: 'save', name: string, data: Buffer, project: number | null, anew: boolean }} */
export function read(m) {
  if (!m || typeof m !== 'object') return null;
  if (m.do === 'open') return { do: 'open' };
  if (m.do !== 'save' || typeof m.name !== 'string' || typeof m.data !== 'string' || !m.data || m.data.length > MOST || m.data.length % 4 || !/^[A-Za-z0-9+/]+={0,2}$/.test(m.data)) return null;
  // A name is a name and never a path.
  const name = m.name.replace(/[\u0000-\u001f\u007f<>:"/\\|?*]/g, '').replace(/^[. ]+|[. ]+$/g, ''), kind = kindOf(name);
  if (!name || name.length > 160 || !KINDS.has(kind)) return null;
  // Only a project is ever written over without a question.
  return { do: 'save', name, data: Buffer.from(m.data, 'base64'), project: kind === 'storey' && Number.isInteger(m.project) ? m.project : null, anew: m.anew === true };
}
