import { build } from 'esbuild';
import { readFileSync, writeFileSync } from 'node:fs';
/* Puts everything into one file that needs no network: Storey.html in the folder above. The apps for Mac and Windows carry the same file. */
const here = new URL('.', import.meta.url).pathname, slim = !process.argv.includes('--plain');
const bundle = async (entry: string, format: 'iife' | 'esm') => (await build({ entryPoints: [here + entry], bundle: true, minify: slim, write: false, format, target: ['chrome120', 'safari17', 'firefox121'], legalComments: 'eof', logLevel: 'error', loader: { '.png': 'dataurl' }, define: { 'process.env.NODE_ENV': '"production"' }, external: ['module', 'fs', 'url', 'path', 'canvas'] })).outputFiles[0].text;
const [program, reader] = await Promise.all([bundle('app/main.ts', 'iife'), bundle('app/reader.ts', 'esm')]), css = (await build({ stdin: { contents: readFileSync(`${here}app/style.css`, 'utf8'), loader: 'css' }, minify: slim, write: false })).outputFiles[0].text;
// Inside a page, the end of a script may only stand at its end.
const safe = (s: string) => s.replace(/<\/(script)/gi, '<\\/$1').replace(/<!--/g, '<\\!--');
const page = readFileSync(`${here}app/page.html`, 'utf8').replace('/*MARK*/', () => `data:image/png;base64,${readFileSync(`${here}app/mark.png`).toString('base64')}`).replace('/*STYLE*/', () => css).replace('/*READER*/', () => safe(reader)).replace('/*PROGRAM*/', () => safe(program));
writeFileSync(`${here}../Storey.html`, page); console.log(`Storey.html: ${(page.length / 1024).toFixed(0)} KB, of which ${(reader.length / 1024).toFixed(0)} KB read PDF files`);
