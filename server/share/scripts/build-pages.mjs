// Turns docs/PRIVACY.md, TERMS.md and SUPPORT.md into the pages the Worker serves at /privacy, /terms
// and /support (src/pages.js). The deploy workflow runs it first; run it yourself before `wrangler dev`:
//   node scripts/build-pages.mjs
// Handles the little Markdown those files use: headings, paragraphs, "- " lists, **bold**, *italic*
// and [links](…), with links between the three files pointing at their pages.
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const docs = join(here, '../../../docs');
const PAGES = { 'PRIVACY.md': 'privacy', 'TERMS.md': 'terms', 'SUPPORT.md': 'support' };

const escape = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

function inline(s) {
  return escape(s)
    .replace(/(\w)'(\w)/g, '$1’$2')
    .replace(/\[([^\]]+)\]\(([^)]+)\)/g, (_, label, href) => `<a href="${PAGES[href] ? '/' + PAGES[href] : href}">${label}</a>`)
    .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
    .replace(/\*([^*]+)\*/g, '<em>$1</em>');
}

function render(markdown) {
  const out = [];
  let title = '', para = [], list = null;
  const endPara = () => { if (para.length) out.push(`<p>${inline(para.join(' '))}</p>`); para = []; };
  const endList = () => { if (list) out.push(`<ul>${list.map((i) => `<li>${inline(i)}</li>`).join('')}</ul>`); list = null; };
  for (const raw of markdown.split('\n')) {
    const line = raw.trimEnd();
    let m;
    if (!line.trim()) { endPara(); endList(); continue; }
    if ((m = line.match(/^(#{1,3}) (.*)$/))) {
      endPara(); endList();
      if (m[1].length === 1) title = m[2];
      out.push(`<h${m[1].length}>${inline(m[2])}</h${m[1].length}>`);
      continue;
    }
    if ((m = line.match(/^- (.*)$/))) { endPara(); (list ??= []).push(m[1]); continue; }
    if (list && /^\s+\S/.test(line)) { list[list.length - 1] += ' ' + line.trim(); continue; }
    endList();
    para.push(line.trim());
  }
  endPara(); endList();
  return { title, body: out.join('\n') };
}

const pages = {};
for (const [file, key] of Object.entries(PAGES)) pages[key] = render(readFileSync(join(docs, file), 'utf8'));
writeFileSync(join(here, '../src/pages.js'),
  '// Made by scripts/build-pages.mjs from docs/PRIVACY.md, TERMS.md and SUPPORT.md: edit those, not this.\n' +
  `export const PAGES = ${JSON.stringify(pages, null, 2)};\n`);
console.log(`Wrote src/pages.js: ${Object.keys(pages).map((k) => '/' + k).join(', ')}`);
