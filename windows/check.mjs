// Goes through the whole path from a brief to a saved file in a window that nobody sees, on any computer that runs Electron:   npm run check
// With a folder at the end, its files stay there, and two pictures. Without one no pictures are taken: Windows never draws a window that isn't shown.
import { existsSync, mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { app, dialog, Menu } from 'electron';

const look = process.argv[2] && !process.argv[2].endsWith('check.mjs') ? process.argv[2] : process.argv[3], work = mkdtempSync(join(tmpdir(), 'storey check ')), out = look ? resolve(look) : join(work, 'seen'); mkdirSync(out, { recursive: true });
Object.assign(process.env, { STOREY_PROFILE: join(work, 'profile'), STOREY_HIDDEN: '1' });
let failed = 0, last = 'the start'; const asked = []; const ok = (yes, what) => { console.log(yes ? `  ok  ${what}` : `  FAILED  ${what}`); last = what; if (!yes) failed++; };
// A check that waits for ever says nothing. This one says how far it came.
setTimeout(() => { console.log(`  FAILED  nothing more happened after: ${last}`); app.exit(1); }, 90_000);
dialog.showSaveDialog = async (_w, o) => { asked.push(o.defaultPath); return { canceled: false, filePath: join(out, o.defaultPath) }; };
const until = async (f) => { for (let i = 0; i < 160; i++) { if (await f()) return true; await new Promise((r) => setTimeout(r, 50)); } return false; };
const text = (n) => (existsSync(join(out, n)) ? readFileSync(join(out, n), 'utf8') : '');
async function check() { try {
  const { open, window } = await import('./main.mjs'), js = (code) => window().webContents.executeJavaScript(`(async () => { ${code} })()`), shot = async (n) => { if (!look) return; await new Promise((r) => setTimeout(r, 500)); writeFileSync(join(out, `${n}.png`), (await window().webContents.capturePage()).toPNG()); };
  const press = (menu, item) => Menu.getApplicationMenu().items.find((i) => i.label === menu).submenu.items.find((i) => i.label === item).click();
  await until(() => window() && window().webContents.getURL() && !window().webContents.isLoading()); ok(await until(() => window().getTitle().endsWith('Storey')), `it is called ${window().getTitle()}`);
  await js(`storey.office.project = { ...storey.office.project, title: 'First' }; document.querySelector('.way')?.click()`);
  await js(`const t = document.querySelector('textarea'); t.value = '2 BHK, kitchen, common bathroom, balcony'; for (const e of ['input', 'change']) t.dispatchEvent(new Event(e, { bubbles: true })); await storey.makeLayouts(); [...document.querySelectorAll('button')].find((b) => b.textContent === 'Work on this one')?.click()`);
  ok(await until(() => js('return storey.office.plan.walls.length > 8')), 'a brief becomes a plan'); await shot('plan');
  press('File', 'Save'); ok(await until(() => text('First.storey')) && asked.join() === 'First.storey', 'Save in the menu asks for a place and writes the file');
  ok(await until(() => js('return storey.office.filed === storey.office.project')), 'the page knows that it is saved');
  const was = text('First.storey'); await js(`storey.office.change('Rename', (p) => ({ ...p, title: 'Second' })); storey.save()`);
  ok(await until(() => text('First.storey').includes('Second')) && asked.length === 1, 'Save again goes into the same file without a question');
  press('Edit', 'Undo'); ok(await until(() => js(`return storey.office.project.title === 'First'`)), 'Undo in the menu takes back the last step'); press('Edit', 'Redo'); await until(() => js(`return storey.office.project.title === 'Second'`));
  press('File', 'Save as…'); ok(await until(() => text('Second.storey')) && asked.length === 2, 'Save as asks again');
  writeFileSync(join(out, 'Older.storey'), was); ok(await open(join(out, 'Older.storey')) && (await js('return storey.office.project.title')) === 'First', 'a project opens from its file');
  await js(`storey.office.change('Rename', (p) => ({ ...p, title: 'Changed' })); storey.save()`); ok(await until(() => text('Older.storey').includes('Changed')) && asked.length === 2, 'and is saved where it was');
  ok(await until(() => js(`return document.body.textContent.includes('Saved')`)), 'and the page says so');
  writeFileSync(join(out, 'Broken.storey'), 'nonsense'); const refused = (await open(join(out, 'Broken.storey'))) === false; await js(`storey.office.change('Rename', (p) => ({ ...p, title: 'Still here' })); storey.save()`);
  ok(await until(() => text('Older.storey').includes('Still here')) && refused && text('Broken.storey') === 'nonsense', 'a damaged file is refused, and never written over');
  await js(`storey.office.tab = 'sheet'; storey.office.tell(); await new Promise((r) => setTimeout(r, 300)); [...document.querySelectorAll('button')].find((b) => b.textContent.trim() === 'Save as PDF')?.click()`);
  ok(await until(() => asked.at(-1).endsWith('.pdf') && text(asked.at(-1)).startsWith('%PDF-')), `a drawing sheet becomes a PDF: ${asked.at(-1)}`); await shot('sheet');
  ok((await js(`try { await fetch('https://example.invalid/'); return 'went' } catch { return 'stopped' }`)) === 'stopped', 'it can’t reach the network');
  await js(`setTimeout(() => { location.href = 'https://example.invalid/' })`); await new Promise((r) => setTimeout(r, 400)); ok(window().webContents.getURL() === 'storey-app://planner/', 'it can’t lead to another page');
  ok((await js('return typeof require + typeof process')) === 'undefinedundefined', 'the page can’t reach the computer');
  await js(`storey.office.project = { ...storey.office.project, title: 'Kept' }; storey.office.keepNow()`); await window().loadURL('storey-app://planner/'); ok((await js('return storey.office.project.title')) === 'Kept', 'the work is still there after a new start');
  app.removeAllListeners('window-all-closed'); app.on('window-all-closed', () => {}); window().close(); ok(await until(() => window() === null), 'the window closes');
} catch (e) { console.log(e); failed++; }
console.log(failed ? `${failed} failed` : 'all passed'); try { rmSync(work, { recursive: true, force: true }); } catch { /* Windows holds the files of a program until it has ended. They lie in the temporary folder. */ } app.exit(failed ? 1 : 0); }
void check();
