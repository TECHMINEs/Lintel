import { existsSync } from 'node:fs';
import { readFile, rename, rm, stat, writeFile } from 'node:fs/promises';
import { basename, dirname, join } from 'node:path';
import { app, BrowserWindow, dialog, ipcMain, Menu, nativeTheme, protocol, session } from 'electron';
import { kindOf, read } from './message.mjs';

/*
 * Storey as a program of its own on Windows. The window shows the same single page that runs in a browser on any computer (see planner/). The page
 * gets nothing from this program except a way to open and save files. It can't reach the network, other files, or any other page.
 */
const here = import.meta.dirname, icon = join(here, 'icon.ico'), HOME = 'storey-app://planner/';
const page = app.isPackaged ? join(process.resourcesPath, 'Storey.html') : join(here, '..', 'Sources', 'StoreyApp', 'Storey.html');
const PROJECTS = [{ name: 'Projects', extensions: ['storey', 'roomwright', 'json'] }];
const NAMES = { storey: 'Storey project', pdf: 'PDF', xlsx: 'Excel', dxf: 'DXF drawing', svg: 'SVG drawing', png: 'Picture', glb: '3D model', html: 'Page for the client' };
app.setName('Storey');
if (process.env.STOREY_PROFILE) app.setPath('userData', process.env.STOREY_PROFILE);
protocol.registerSchemesAsPrivileged([{ scheme: 'storey-app', privileges: { standard: true, secure: true } }]);

/** @type {BrowserWindow | null} */
let win = null;
/** The file that a project lies in, and the page's number of that project. @type {{ path: string, project: number } | null} */
let home = null;
let ready = null;
const ask = (code) => win.webContents.executeJavaScript(code);
const say = (words, bad = false) => ask(`storey.office.say(${JSON.stringify(words)}, ${bad})`).catch(() => {});

/** The page looks a project over from end to end before it shows anything of it. */
export async function open(path) {
  await ready;
  const name = basename(path); let text;
  try { if ((await stat(path)).size > 60_000_000) throw new Error('too large'); text = await readFile(path, 'utf8'); } catch { await say(`${name} can’t be read.`, true); return false; }
  const no = await ask(`storey.openText(${JSON.stringify(name)}, ${JSON.stringify(text)})`);
  if (!(no > 0)) return false;
  home = { path, project: no }; app.addRecentDocument(path); return true;
}
async function choose() { const r = await dialog.showOpenDialog(win, { properties: ['openFile'], filters: PROJECTS }); if (!r.canceled && r.filePaths[0]) await open(r.filePaths[0]); }

/** A project goes back into its own file. Everything else, and a project without a file, asks where to. */
async function save(f) {
  let to = f.project !== null && !f.anew && home?.project === f.project && existsSync(home.path) ? home.path : null;
  if (!to) {
    const kind = kindOf(f.name), r = await dialog.showSaveDialog(win, { defaultPath: f.name, filters: [{ name: NAMES[kind], extensions: [kind] }] });
    if (r.canceled || !r.filePath) return; to = r.filePath;
  }
  try { await put(to, f.data); } catch (e) { await say(`${basename(to)} couldn’t be saved. ${e.code === 'EBUSY' || e.code === 'EPERM' ? 'Another program has it open.' : e.message}`, true); return; }
  if (f.project !== null) { home = { path: to, project: f.project }; app.addRecentDocument(to); await ask(`storey.wasSaved(${f.project})`); }
  await say(`${basename(to)} is saved.`);
}
/** Written beside the old file first, so that a crash in the middle leaves the old one whole. A virus scanner may hold a file for a moment. */
async function put(to, data) {
  const beside = join(dirname(to), `.${basename(to)}.${process.pid}.new`); await writeFile(beside, data);
  for (let i = 0; ; i++) { try { await rename(beside, to); return; } catch (e) { if (i === 6 || !['EPERM', 'EBUSY', 'EACCES'].includes(e.code)) { await rm(beside, { force: true }); throw e; } await new Promise((r) => setTimeout(r, 60 * 2 ** i)); } }
}

// Taking back means the words in a field while somebody types there, and the plan otherwise.
const back = (word) => `/^(INPUT|TEXTAREA)$/.test(document.activeElement?.tagName) ? document.execCommand('${word}') : storey.office.${word}()`;
const does = (code) => () => { if (win) void ask(`${code}; null`).catch(() => {}); };
const menu = () => Menu.buildFromTemplate([
  ...(process.platform === 'darwin' ? [{ role: 'appMenu' }] : []),
  { label: 'File', submenu: [{ label: 'New project', accelerator: 'CmdOrCtrl+N', click: does('storey.begin()') }, { label: 'Open…', accelerator: 'CmdOrCtrl+O', click: () => void choose() }, { type: 'separator' }, { label: 'Save', accelerator: 'CmdOrCtrl+S', click: does('storey.save()') }, { label: 'Save as…', accelerator: 'CmdOrCtrl+Shift+S', click: does('storey.save(true)') }, { type: 'separator' }, { role: 'quit', label: 'Close Storey' }] },
  { label: 'Edit', submenu: [{ label: 'Undo', accelerator: 'CmdOrCtrl+Z', click: does(back('undo')) }, { label: 'Redo', accelerator: 'CmdOrCtrl+Shift+Z', click: does(back('redo')) }, { type: 'separator' }, { role: 'cut' }, { role: 'copy' }, { role: 'paste' }, { role: 'selectAll' }] },
  { label: 'View', submenu: [{ role: 'togglefullscreen', label: 'Whole screen' }] },
  { label: 'Help', submenu: [{ label: 'Help and keys', accelerator: 'F1', click: does('storey.help()') }, { label: 'About Storey', click: () => void dialog.showMessageBox(win, { icon, title: 'About Storey', message: `Storey ${app.getVersion()}`, detail: 'Plans rooms and floors. Its sizes are planning habits, not a building code, and nothing it says is an approval.\n\nReads PDF files with PDF.js by Mozilla, under the Apache License 2.0.\n\n© 2026 Pranav Jangid, TECHMINES' }) }] },
]);

/** A project among the words that the program was started with, as when somebody double-clicks it. */
const given = (words) => words.slice(1).find((w) => /\.(storey|roomwright)$/i.test(w) && existsSync(w));
async function start() {
  protocol.handle('storey-app', async (q) => (q.url === HOME ? new Response(await readFile(page), { headers: { 'content-type': 'text/html; charset=utf-8' } }) : new Response(null, { status: 404 })));
  const s = session.defaultSession;
  s.webRequest.onBeforeRequest((d, answer) => answer({ cancel: !/^(storey-app|blob|data|devtools):/.test(d.url) }));
  s.setPermissionRequestHandler((_w, _p, answer) => answer(false)); s.setPermissionCheckHandler(() => false);
  Menu.setApplicationMenu(menu());
  win = new BrowserWindow({ width: 1440, height: 900, minWidth: 900, minHeight: 600, show: false, icon, title: 'Storey', backgroundColor: nativeTheme.shouldUseDarkColors ? '#1b211f' : '#ffffff', webPreferences: { contextIsolation: true, sandbox: true, nodeIntegration: false, spellcheck: false, preload: join(here, 'preload.cjs') } });
  win.webContents.on('will-navigate', (e) => e.preventDefault()); win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  win.webContents.on('render-process-gone', () => win?.reload());
  // Work is kept a moment after each change. The window waits for that, but not for a page that doesn't answer.
  let kept = false; win.on('close', (e) => { if (kept || !win) return; e.preventDefault(); void Promise.race([ask('storey.office.keepNow(); null').catch(() => {}), new Promise((r) => setTimeout(r, 2000))]).then(() => { kept = true; win?.close(); }); });
  win.on('closed', () => { win = null; });
  if (!process.env.STOREY_HIDDEN) win.once('ready-to-show', () => { win?.maximize(); win?.show(); });
  ready = win.loadURL(HOME); await ready;
}
ipcMain.on('page', (e, m) => { if (!win || e.sender !== win.webContents || e.senderFrame !== win.webContents.mainFrame || e.senderFrame.url !== HOME) return; const w = read(m); if (w?.do === 'open') void choose(); else if (w) void save(w); });
app.on('window-all-closed', () => app.quit());
app.on('open-file', (e, path) => { e.preventDefault(); void app.whenReady().then(() => open(path)); });
app.on('second-instance', (_e, words) => { if (!win) return; if (win.isMinimized()) win.restore(); win.focus(); const f = given(words); if (f) void open(f); });
export const window = () => win;
if (!app.requestSingleInstanceLock()) app.quit();
// Electron is only ready when this file has been read to its end, so nothing may wait for it here.
else void app.whenReady().then(start).then(() => { const f = given(process.argv); if (f) void open(f); }).catch((e) => { dialog.showErrorBox('Storey can’t start', `A part of it is missing or damaged. Install it again. Your projects are not touched by that.\n\n${e.message}`); app.exit(1); });
