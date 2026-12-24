import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { read } from './message.mjs';

const message = (name, data = 'JVBERi0=', more = {}) => ({ do: 'save', name, data, ...more });
test('a file keeps its name and content', () => { const f = read(message('Villa, A-01 rev 2.pdf')); assert.equal(f.name, 'Villa, A-01 rev 2.pdf'); assert.equal(f.data.toString(), '%PDF-'); assert.equal(f.project, null); });
test('a name is never a path', () => { for (const [a, b] of [['../../Windows/x.pdf', 'Windowsx.pdf'], ['C:\\Users\\x.pdf', 'CUsersx.pdf'], ['.hidden.pdf', 'hidden.pdf'], ['a\u0000b\n.pdf', 'ab.pdf']]) assert.equal(read(message(a))?.name, b); });
test('other kinds of file are dropped', () => { for (const n of ['run.cmd', 'x.exe', 'x.pdf.lnk', 'noending', '', '.pdf', `${'a'.repeat(200)}.pdf`]) assert.equal(read(message(n)), null, n); });
test('only opening and saving are known', () => { assert.deepEqual(read({ do: 'open', more: 1 }), { do: 'open' }); for (const m of [{ do: 'delete', name: 'a.pdf', data: 'JVBERi0=' }, message('a.pdf', ''), message('a.pdf', 'not base64 !'), message('a.pdf', 5), 'save', null, { name: 'a.pdf' }]) assert.equal(read(m), null); });
test('only a project goes back into its own file', () => { assert.equal(read(message('Villa.storey', undefined, { project: 3 })).project, 3); assert.equal(read(message('Villa.pdf', undefined, { project: 3 })).project, null); assert.equal(read(message('Villa.storey', undefined, { project: '3' })).project, null); assert.equal(read(message('Villa.storey', undefined, { project: 3, anew: true })).anew, true); });
test('both apps carry the same version', () => { const v = (f) => JSON.parse(readFileSync(new URL(f, import.meta.url), 'utf8')).version; assert.equal(v('./package.json'), v('../planner/package.json')); });
