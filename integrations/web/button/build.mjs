// Kullanım: node web/button/build.mjs https://minilist.co
// Çıktı: web/public/bookmarklet.txt (javascript: linki) ve install-button.html içindeki href güncellenir.
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const app = (process.argv[2] || 'https://minilist.co').replace(/\/$/, '');
if (!/^https:\/\/[a-z0-9.-]+(:\d+)?$/i.test(app) && !/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(app)) {
  throw new Error('APP adresi https://alanadi biçiminde olmalı');
}

let src = readFileSync(join(here, 'minilist-button.js'), 'utf8');
src = src.replace(/\/\*[\s\S]*?\*\//g, '')                  // blok yorumlar
         .split('\n').map((l) => l.trim()).filter(Boolean).join('\n')
         .replace('__MINILIST_APP__', app);
if (/(^|[^:])\/\/(?![^'"]*['"])/m.test(src.replace(/https?:\/\/[^'"\s]*/g, ''))) {
  throw new Error('Kaynakta tek satırlık yorum var; bookmarklet bozulur');
}
const bookmarklet = 'javascript:' + encodeURIComponent(src);

const pub = join(here, '..', 'public');
writeFileSync(join(pub, 'bookmarklet.txt'), bookmarklet + '\n');
const installPath = join(pub, 'install-button.html');
const html = readFileSync(installPath, 'utf8').replace(/href="javascript:[^"]*"/, `href="${bookmarklet.replace(/"/g, '%22')}"`);
writeFileSync(installPath, html);
console.log(`bookmarklet: ${bookmarklet.length} karakter → ${app}`);
