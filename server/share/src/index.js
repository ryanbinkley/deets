// Deets' sharing server, a Cloudflare Worker with one Durable Object per share.
//
// The owner's iPhone seals each partner's copy of their stats with a key only that partner's phone
// has (the key travels in the invite link after the "#", which browsers never send to a server). This
// Worker only ever stores the sealed bytes: it can't read them, and neither can anyone who runs it.
// It logs nothing.
//
// Routes
//   GET    /                      JoshDeets' home page, with links to the three below
//   GET    /privacy, /terms, /support   pages made from docs/*.md (scripts/build-pages.mjs)
//   GET    /j/:id                 the invite page: opens Deets with the link (key included, from the "#")
//   POST   /v1/shares             → { id, ownerToken }           a new, empty share
//   PUT    /v1/shares/:id         owner: the sealed copy (raw bytes) → { joined, joinedAt, readAt }
//   GET    /v1/shares/:id/status  owner: → { joined, joinedAt, readAt, sentAt }
//   DELETE /v1/shares/:id         owner: stop sharing; everything is wiped
//   POST   /v1/shares/:id/join    whoever opens the link first: → { readToken }; the link then stops working
//   GET    /v1/shares/:id         partner: the sealed copy (X-Sent-At: when the owner sent it)
//   DELETE /v1/shares/:id/partner partner: leave; everything is wiped
//
// A share nobody has touched for a year is wiped by itself.

import { DurableObject } from 'cloudflare:workers';
import { PAGES } from './pages.js';

const MAX_BYTES = 8 * 1024 * 1024;   // a sealed copy; years of every section are well under 1 MB
const CHUNK = 1024 * 1024;           // Durable Object values stay under their 2 MB limit
const IDLE_WIPE_MS = 365 * 24 * 3600 * 1000;
const APP_STORE_URL = '';           // set once Deets is in the App Store

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname.split('/').filter(Boolean);
    const method = request.method;

    if (method === 'GET' && path.length === 0) return sitePage(env, null);
    if (method === 'GET' && path.length === 1 && Object.hasOwn(PAGES, path[0])) return sitePage(env, path[0]);

    if (method === 'GET' && path.length === 2 && path[0] === 'j' && validId(path[1])) {
      return invitePage(path[1]);
    }

    if (path[0] !== 'v1' || path[1] !== 'shares') return text(404, 'Not found.');

    if (method === 'POST' && path.length === 2) {
      const id = randomToken(16);
      const ownerToken = randomToken(32);
      await stub(env, id).create(await sha256(ownerToken));
      return json(201, { id, ownerToken });
    }

    const id = path[2];
    if (!validId(id)) return text(404, 'Not found.');
    const share = stub(env, id);
    const token = bearer(request);

    if (path.length === 3 && method === 'PUT') {
      if (!token) return text(401, 'Missing token.');
      const length = Number(request.headers.get('Content-Length') ?? 0);
      if (length > MAX_BYTES) return text(413, 'Too big.');
      const body = new Uint8Array(await request.arrayBuffer());
      if (body.length === 0 || body.length > MAX_BYTES) return text(413, 'Empty or too big.');
      const result = await share.put(await sha256(token), body);
      return result ? json(200, result) : text(403, 'Not your share.');
    }

    if (path.length === 4 && path[3] === 'status' && method === 'GET') {
      if (!token) return text(401, 'Missing token.');
      const result = await share.status(await sha256(token));
      return result ? json(200, result) : text(403, 'Not your share.');
    }

    if (path.length === 3 && method === 'DELETE') {
      if (!token) return text(401, 'Missing token.');
      return (await share.wipe(await sha256(token), 'owner')) ? text(200, 'Gone.') : text(403, 'Not your share.');
    }

    if (path.length === 4 && path[3] === 'join' && method === 'POST') {
      const readToken = randomToken(32);
      const ok = await share.join(await sha256(readToken));
      return ok ? json(200, { readToken }) : text(409, 'This invite has already been used.');
    }

    if (path.length === 3 && method === 'GET') {
      if (!token) return text(401, 'Missing token.');
      const result = await share.read(await sha256(token));
      if (result === null) return text(403, 'Not shared with you (any more).');
      if (result.bytes === null) return new Response(null, { status: 204, headers: noStore() });
      return new Response(result.bytes, {
        status: 200,
        headers: { ...noStore(), 'Content-Type': 'application/octet-stream', 'X-Sent-At': String(result.sentAt) },
      });
    }

    if (path.length === 4 && path[3] === 'partner' && method === 'DELETE') {
      if (!token) return text(401, 'Missing token.');
      return (await share.wipe(await sha256(token), 'partner')) ? text(200, 'Gone.') : text(403, 'Not shared with you.');
    }

    return text(404, 'Not found.');
  },
};

/// One share: who may write (the owner's token hash), who may read (the partner's, once they join),
/// and the sealed copy in 1 MB pieces.
export class Share extends DurableObject {
  async create(ownerHash) {
    await this.ctx.storage.deleteAll();
    await this.ctx.storage.put({ ownerHash, createdAt: Date.now() });
    await this.touch();
  }

  async put(ownerHash, bytes) {
    if (!(await this.isOwner(ownerHash))) return null;
    const old = (await this.ctx.storage.get('chunks')) ?? 0;
    const pieces = Math.ceil(bytes.length / CHUNK);
    const entries = { chunks: pieces, sentAt: Date.now() };
    for (let i = 0; i < pieces; i++) entries[`chunk${i}`] = bytes.slice(i * CHUNK, (i + 1) * CHUNK);
    await this.ctx.storage.put(entries);
    for (let i = pieces; i < old; i++) await this.ctx.storage.delete(`chunk${i}`);
    await this.touch();
    return this.summary();
  }

  async status(ownerHash) {
    if (!(await this.isOwner(ownerHash))) return null;
    return this.summary();
  }

  async join(readHash) {
    const owner = await this.ctx.storage.get('ownerHash');
    if (!owner || (await this.ctx.storage.get('readHash'))) return false;
    await this.ctx.storage.put({ readHash, joinedAt: Date.now() });
    await this.touch();
    return true;
  }

  async read(readHash) {
    const stored = await this.ctx.storage.get('readHash');
    if (!stored || !same(stored, readHash)) return null;
    await this.ctx.storage.put('readAt', Date.now());
    await this.touch();
    const pieces = (await this.ctx.storage.get('chunks')) ?? 0;
    if (pieces === 0) return { bytes: null, sentAt: 0 };
    const keys = Array.from({ length: pieces }, (_, i) => `chunk${i}`);
    const got = await this.ctx.storage.get(keys);
    const parts = keys.map((k) => got.get(k));
    if (parts.some((p) => !p)) return { bytes: null, sentAt: 0 };
    const total = parts.reduce((n, p) => n + p.length, 0);
    const bytes = new Uint8Array(total);
    let at = 0;
    for (const p of parts) { bytes.set(p, at); at += p.length; }
    return { bytes, sentAt: (await this.ctx.storage.get('sentAt')) ?? 0 };
  }

  async wipe(hash, who) {
    const stored = await this.ctx.storage.get(who === 'owner' ? 'ownerHash' : 'readHash');
    if (!stored || !same(stored, hash)) return false;
    await this.ctx.storage.deleteAlarm();
    await this.ctx.storage.deleteAll();
    return true;
  }

  async alarm() {
    await this.ctx.storage.deleteAll();
  }

  async isOwner(hash) {
    const stored = await this.ctx.storage.get('ownerHash');
    return !!stored && same(stored, hash);
  }

  async summary() {
    const s = await this.ctx.storage.get(['joinedAt', 'readAt', 'sentAt']);
    return {
      joined: !!s.get('joinedAt'),
      joinedAt: s.get('joinedAt') ?? null,
      readAt: s.get('readAt') ?? null,
      sentAt: s.get('sentAt') ?? null,
    };
  }

  async touch() {
    await this.ctx.storage.setAlarm(Date.now() + IDLE_WIPE_MS);
  }
}

function stub(env, id) {
  return env.SHARES.get(env.SHARES.idFromName(id));
}

function validId(id) {
  return typeof id === 'string' && /^[A-Za-z0-9_-]{16,64}$/.test(id);
}

function bearer(request) {
  const h = request.headers.get('Authorization') ?? '';
  const m = /^Bearer ([A-Za-z0-9_-]{16,128})$/.exec(h);
  return m ? m[1] : null;
}

function randomToken(bytes) {
  const b = crypto.getRandomValues(new Uint8Array(bytes));
  return btoa(String.fromCharCode(...b)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function sha256(textValue) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(textValue));
  return new Uint8Array(digest);
}

function same(a, b) {
  const x = a instanceof Uint8Array ? a : new Uint8Array(a);
  const y = b instanceof Uint8Array ? b : new Uint8Array(b);
  return x.length === y.length && crypto.subtle.timingSafeEqual(x, y);
}

function invitePage(id) {
  // The key is after the "#", so it never reaches this server; the page's script passes it to Deets.
  const store = APP_STORE_URL
    ? `<p class="small">Don’t have JoshDeets yet? <a href="${APP_STORE_URL}">Get it on the App Store</a>, then come back and tap Open again.</p>`
    : `<p class="small">Don’t have JoshDeets yet? Ask for an invite to try it, then come back and tap Open again.</p>`;
  const html = `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<meta name="robots" content="noindex">
<title>Shared with you in JoshDeets</title>
<style>
  :root { color-scheme: light dark; }
  body { font: 17px -apple-system, system-ui, sans-serif; margin: 0; padding: 64px 24px; max-width: 420px;
         background: #fff; color: #111; }
  @media (prefers-color-scheme: dark) { body { background: #000; color: #f2f2f2; } }
  h1 { font-weight: 300; font-size: 34px; margin: 0 0 12px; letter-spacing: -0.5px; }
  p { line-height: 1.4; color: #6b6b6b; }
  a.button { display: block; text-align: center; padding: 16px; border-radius: 14px; background: #111;
             color: #fff; text-decoration: none; font-weight: 600; margin: 28px 0 20px; }
  @media (prefers-color-scheme: dark) { a.button { background: #f2f2f2; color: #000; } }
  .small { font-size: 14px; }
</style></head>
<body>
<h1 id="title">Shared with you</h1>
<p>Someone is sharing their Deets with you, so you can keep each other on track. Open it in JoshDeets on your iPhone to see it.</p>
<a class="button" id="open" href="#">Open in JoshDeets</a>
${store}
<p class="small">The link works once: after you open it, it’s yours.</p>
<script>
  const hash = location.hash.slice(1);
  const app = 'deets://join/${id}' + (hash ? '#' + hash : '');
  document.getElementById('open').href = app;
  const name = new URLSearchParams(hash).get('n');
  if (name) document.getElementById('title').textContent = name.slice(0, 40) + ' shared their Deets';
</script>
</body></html>`;
  return new Response(html, {
    status: 200,
    headers: { ...noStore(), 'Content-Type': 'text/html; charset=utf-8', 'Referrer-Policy': 'no-referrer' },
  });
}

// The app icon, drawn small: the year view in dots (scripts/app_icon.py draws the real one).
const ICON = (() => {
  const rows = [[42, 60, 0, 60, 27], [60, 0, 42, 27, 60], [27, 42, 60, 0, 42], [0, 60, 27, 42, 60], [60, 27, 0, 60, 42]];
  const colors = ['#FF4D1A', '#F0A000', '#0FA855', '#2F6BFF', '#8A4DFF'];
  const dots = rows.flatMap((row, i) => row.map((r, j) =>
    `<circle cx="${232 + 140 * j}" cy="${232 + 140 * i}" r="${r || 13}" fill="${r ? colors[i] : '#D4D4D4'}"/>`)).join('');
  return `<svg class="icon" viewBox="0 0 1024 1024" aria-hidden="true"><rect width="1024" height="1024" rx="230" fill="#fff"/>${dots}</svg>`;
})();

// How to reach the developer, from SUPPORT_CONTACT (wrangler.toml): an email address or a web address.
function contact(env) {
  const c = String(env.SUPPORT_CONTACT ?? '').trim();
  const safe = c.replace(/[&<>"']/g, (ch) => `&#${ch.charCodeAt(0)};`);
  if (/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(c)) return `Email <a href="mailto:${safe}">${safe}</a>.`;
  if (/^https:\/\/\S+$/.test(c)) return `<a href="${safe}">${safe}</a>`;
  return c ? safe : 'Contact details are on their way.';
}

function sitePage(env, key) {
  const page = key ? PAGES[key] : null;
  const store = APP_STORE_URL ? `<p><a class="button" href="${APP_STORE_URL}">Get it on the App Store</a></p>` : '';
  const body = page
    ? page.body.replace('<p>{{contact}}</p>', `<p>${contact(env)}</p>`)
    : `<div class="hero">${ICON}<h1>JoshDeets</h1></div>
<p class="lede">Drinks, meditation, sleep, activity and weight, each against plans you set. Your year in dots, on your iPhone.</p>${store}`;
  const nav = [['privacy', 'Privacy'], ['terms', 'Terms'], ['support', 'Support']]
    .map(([k, label]) => `<a href="/${k}"${k === key ? ' aria-current="page"' : ''}>${label}</a>`).join('');
  const html = `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${page ? page.title : 'JoshDeets'}</title>
<style>
  :root { color-scheme: light dark; --ink: #111; --muted: #6b6b6b; --line: #eaeaea; --bg: #fff; }
  @media (prefers-color-scheme: dark) { :root { --ink: #f2f2f2; --muted: #9a9a9a; --line: #262626; --bg: #000; } }
  body { font: 17px/1.5 -apple-system, system-ui, sans-serif; margin: 0 auto; padding: 40px 24px 64px; max-width: 680px;
         background: var(--bg); color: var(--ink); }
  header a { display: inline-flex; align-items: center; gap: 10px; color: var(--ink); text-decoration: none; font-weight: 600; }
  header .icon { width: 32px; height: 32px; }
  .icon { border-radius: 22%; box-shadow: 0 0 0 1px var(--line); }
  h1 { font-weight: 300; font-size: 34px; line-height: 1.1; letter-spacing: -0.5px; margin: 36px 0 12px; }
  h2 { font-size: 19px; font-weight: 600; margin: 32px 0 6px; }
  p, li { color: var(--ink); }
  em { color: var(--muted); font-style: normal; font-size: 15px; }
  a { color: var(--ink); }
  ul { padding-left: 20px; }
  .hero { display: flex; flex-direction: column; align-items: flex-start; margin-top: 32px; }
  .hero .icon { width: 96px; height: 96px; }
  .hero h1 { margin-top: 20px; }
  .lede { color: var(--muted); font-size: 19px; }
  .button { display: inline-block; padding: 14px 22px; border-radius: 14px; background: var(--ink); color: var(--bg);
            text-decoration: none; font-weight: 600; }
  footer { margin-top: 56px; padding-top: 16px; border-top: 1px solid var(--line); display: flex; gap: 20px; font-size: 15px; }
  footer a { color: var(--muted); text-decoration: none; }
  footer a[aria-current] { color: var(--ink); }
</style></head>
<body>
${page ? `<header><a href="/">${ICON}JoshDeets</a></header>` : ''}
<main>
${body}
</main>
<footer>${nav}</footer>
</body></html>`;
  return new Response(html, {
    status: 200,
    headers: { 'Cache-Control': 'public, max-age=300', 'Content-Type': 'text/html; charset=utf-8' },
  });
}

function noStore() {
  return { 'Cache-Control': 'no-store' };
}

function json(status, body) {
  return new Response(JSON.stringify(body), { status, headers: { ...noStore(), 'Content-Type': 'application/json' } });
}

function text(status, message) {
  return new Response(message, { status, headers: { ...noStore(), 'Content-Type': 'text/plain; charset=utf-8' } });
}
