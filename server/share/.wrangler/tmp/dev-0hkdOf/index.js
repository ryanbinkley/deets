var __defProp = Object.defineProperty;
var __name = (target, value) => __defProp(target, "name", { value, configurable: true });

// src/index.js
import { DurableObject } from "cloudflare:workers";

// src/pages.js
var PAGES = {
  "privacy": {
    "title": "JoshDeets privacy policy",
    "body": `<h1>JoshDeets privacy policy</h1>
<p><em>Last updated December 22, 2026.</em></p>
<p>JoshDeets is a tracker for iPhone: drinks, meditation, sleep, activity and weight, each against plans you set. It has no accounts, no ads and no analytics. It doesn\u2019t sell your information, and it doesn\u2019t share it with anyone you haven\u2019t chosen.</p>
<h2>What you log</h2>
<p>Drinks you log, your plans and your settings are kept on your iPhone. If iCloud is on, they also sync through your own private iCloud database, which only you can read. The developer can\u2019t see it.</p>
<p>If you add a history file from another app, it\u2019s read on your iPhone and nothing is sent anywhere. Exporting your drinks makes a file on your iPhone that you choose where to send.</p>
<h2>Your answers when you start</h2>
<p>When you first open JoshDeets, it asks about your drinking to suggest a plan. Your answers are read on your iPhone, with Apple Intelligence where it\u2019s available. They aren\u2019t sent anywhere.</p>
<h2>Apple Health</h2>
<p>If you allow it, JoshDeets reads from Apple Health:</p>
<ul><li><strong>Mindful Minutes</strong>, for your meditation sessions.</li><li><strong>Sleep</strong> and <strong>heart rate</strong>, for your nights.</li><li><strong>Workouts</strong>, <strong>steps</strong> and <strong>heart rate</strong>, for your active days.</li><li><strong>Weight</strong> and <strong>body fat percentage</strong>, for your weigh-ins.</li></ul>
<p>JoshDeets only reads; it never writes to Apple Health. What it reads stays on your iPhone: a copy is kept there, with complete file protection and left out of backups, so screens open quickly. It isn\u2019t copied to iCloud and isn\u2019t sent anywhere, unless you share it with someone you choose (below). Data from Apple Health is never used for advertising. You can turn access off in Settings \u203A Privacy &amp; Security \u203A Health \u203A JoshDeets.</p>
<h2>Sharing with someone you choose</h2>
<p>If you choose to, Settings \u203A Sharing lets people you invite see your stats, read-only, to keep you on track. You choose per person which sections they see (Drinks, Meditate, Sleep, Activity, Weight). They see all the history in those sections, every entry and your plans. You can change that or stop sharing at any time, and they can stop following.</p>
<p>Each person\u2019s copy is compressed and sealed on your iPhone with a key that only their iPhone has. The key travels inside the invite link, after the &quot;#&quot;, which browsers and apps never send to a server. The sealed copy goes to JoshDeets' sharing server, which keeps it for them to fetch. The server can\u2019t open it, and neither can the developer. The server keeps no logs and no names, only the sealed copies and when each was sent and read. Stopping sharing deletes the copy from the server, and a share nobody touches for a year is deleted by itself. The server runs on Cloudflare.</p>
<p>To keep the people you share with up to date, JoshDeets sends updates when you open it, after you log, and in the background when Apple Health has new data, once your iPhone is unlocked. Oura\u2019s daily activity score is never shared. On their iPhone, the copy is kept with complete file protection and left out of backups, and it\u2019s deleted when either of you stops.</p>
<h2>Oura</h2>
<p>If you connect your Oura account, JoshDeets reads your sleep summaries (sleep score and what goes into it, restfulness, deep and REM sleep, heart rate and HRV) straight from Oura\u2019s service to your iPhone. Activity plans also read Oura\u2019s daily activity score, to compare with your active days; it stays in memory while the app is open and isn\u2019t saved.</p>
<p>Signing in passes through JoshDeets' sign-in helper, a small service that trades Oura\u2019s one-time sign-in code for access and renews that access when it expires. It stores nothing and keeps no logs, and your sleep data never passes through it. The access Oura grants is kept in your iPhone\u2019s Keychain. Disconnect any time in JoshDeets \u203A Settings, or from your Oura account.</p>
<h2>Reminders</h2>
<p>Check-in reminders are scheduled on your iPhone. Nothing about them is sent anywhere.</p>
<h2>Testing builds</h2>
<p>In TestFlight builds only, your answers to the first-launch questions, how JoshDeets read them, the plan you chose and anything you type in the plan feedback box are sent to the developer, to improve how JoshDeets suggests plans. They\u2019re tied to a random tester number, not your name, and include no health data. App Store builds don\u2019t send this.</p>
<h2>Children</h2>
<p>JoshDeets is meant for adults and isn\u2019t directed at children.</p>
<h2>Changes</h2>
<p>If this policy changes, the new version will be posted here with a new date.</p>
<h2>Contact</h2>
<p>Questions about privacy: see <a href="/support">Support</a>.</p>`
  },
  "terms": {
    "title": "JoshDeets terms of use",
    "body": '<h1>JoshDeets terms of use</h1>\n<p><em>Last updated December 22, 2026.</em></p>\n<ul><li>JoshDeets helps you keep track of drinks, meditation, sleep, activity and weight against plans you set. It isn\u2019t medical advice, a diagnosis or treatment. If you\u2019re worried about your drinking, your sleep or your health, talk to a doctor. If stopping drinking might be unsafe for you, get medical help before you cut down.</li><li>Numbers in JoshDeets come from what you log and from Apple Health or Oura. They can be wrong or late.</li><li>When you share your stats with someone, you choose who sees them. They see what you share until you stop sharing, and anything they\u2019ve already seen can\u2019t be taken back.</li><li>JoshDeets is provided as it is, without warranties. Use it at your own discretion.</li><li>Connecting Oura is optional and also subject to Oura\u2019s own terms.</li><li>Apple\u2019s standard license for apps from the App Store also applies.</li><li>See the <a href="/privacy">privacy policy</a> for what JoshDeets does with your information.</li></ul>'
  },
  "support": {
    "title": "JoshDeets support",
    "body": '<h1>JoshDeets support</h1>\n<p>JoshDeets tracks drinks, meditation, sleep, activity and weight on your iPhone, each against plans you set.</p>\n<h2>Contact</h2>\n<p>{{contact}}</p>\n<h2>Common questions</h2>\n<p><strong>Sleep, Activity, Weight or Meditate is empty.</strong> These read from Apple Health. Check Settings \u203A Privacy &amp; Security \u203A Health \u203A JoshDeets and turn on what you\u2019d like it to read. They fill in once the app that measures them (your Apple Watch, Oura, a scale, a meditation app) saves to Apple Health.</p>\n<p><strong>How do I share my stats with someone?</strong> Open Settings \u203A Sharing \u203A Invite someone, choose what they can see, and send them the link. They open it on their iPhone with JoshDeets installed. You can change what each person sees, or stop sharing, at any time.</p>\n<p><strong>Can the developer see my data?</strong> No. What you log syncs only through your own private iCloud, and copies you share are sealed so that only the person you invited can open them. See the <a href="/privacy">privacy policy</a>.</p>\n<p><strong>How do I move my drinks to a new iPhone?</strong> Sign in to the same iCloud account with iCloud on, and your drinks and plans come across. Apple Health data moves with your Health backup, as usual.</p>\n<p><strong>How do I export or delete my data?</strong> Settings \u203A Data exports your drinks as a file. Deleting JoshDeets removes what\u2019s on your iPhone; to remove the iCloud copy too, go to Settings \u203A your name \u203A iCloud \u203A Manage Account Storage \u203A JoshDeets.</p>\n<p><strong>What\u2019s a standard drink?</strong> 10 grams of pure alcohol, the measure the World Health Organization uses. JoshDeets works out each drink\u2019s standard drinks from its size and strength.</p>'
  }
};

// src/index.js
var MAX_BYTES = 8 * 1024 * 1024;
var CHUNK = 1024 * 1024;
var IDLE_WIPE_MS = 365 * 24 * 3600 * 1e3;
var APP_STORE_URL = "";
var src_default = {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname.split("/").filter(Boolean);
    const method = request.method;
    if (method === "GET" && path.length === 0) return sitePage(env, null);
    if (method === "GET" && path.length === 1 && Object.hasOwn(PAGES, path[0])) return sitePage(env, path[0]);
    if (method === "GET" && path.length === 2 && path[0] === "j" && validId(path[1])) {
      return invitePage(path[1]);
    }
    if (path[0] !== "v1" || path[1] !== "shares") return text(404, "Not found.");
    if (method === "POST" && path.length === 2) {
      const id2 = randomToken(16);
      const ownerToken = randomToken(32);
      await stub(env, id2).create(await sha256(ownerToken));
      return json(201, { id: id2, ownerToken });
    }
    const id = path[2];
    if (!validId(id)) return text(404, "Not found.");
    const share = stub(env, id);
    const token = bearer(request);
    if (path.length === 3 && method === "PUT") {
      if (!token) return text(401, "Missing token.");
      const length = Number(request.headers.get("Content-Length") ?? 0);
      if (length > MAX_BYTES) return text(413, "Too big.");
      const body = new Uint8Array(await request.arrayBuffer());
      if (body.length === 0 || body.length > MAX_BYTES) return text(413, "Empty or too big.");
      const result = await share.put(await sha256(token), body);
      return result ? json(200, result) : text(403, "Not your share.");
    }
    if (path.length === 4 && path[3] === "status" && method === "GET") {
      if (!token) return text(401, "Missing token.");
      const result = await share.status(await sha256(token));
      return result ? json(200, result) : text(403, "Not your share.");
    }
    if (path.length === 3 && method === "DELETE") {
      if (!token) return text(401, "Missing token.");
      return await share.wipe(await sha256(token), "owner") ? text(200, "Gone.") : text(403, "Not your share.");
    }
    if (path.length === 4 && path[3] === "join" && method === "POST") {
      const readToken = randomToken(32);
      const ok = await share.join(await sha256(readToken));
      return ok ? json(200, { readToken }) : text(409, "This invite has already been used.");
    }
    if (path.length === 3 && method === "GET") {
      if (!token) return text(401, "Missing token.");
      const result = await share.read(await sha256(token));
      if (result === null) return text(403, "Not shared with you (any more).");
      if (result.bytes === null) return new Response(null, { status: 204, headers: noStore() });
      return new Response(result.bytes, {
        status: 200,
        headers: { ...noStore(), "Content-Type": "application/octet-stream", "X-Sent-At": String(result.sentAt) }
      });
    }
    if (path.length === 4 && path[3] === "partner" && method === "DELETE") {
      if (!token) return text(401, "Missing token.");
      return await share.wipe(await sha256(token), "partner") ? text(200, "Gone.") : text(403, "Not shared with you.");
    }
    return text(404, "Not found.");
  }
};
var Share = class extends DurableObject {
  static {
    __name(this, "Share");
  }
  async create(ownerHash) {
    await this.ctx.storage.deleteAll();
    await this.ctx.storage.put({ ownerHash, createdAt: Date.now() });
    await this.touch();
  }
  async put(ownerHash, bytes) {
    if (!await this.isOwner(ownerHash)) return null;
    const old = await this.ctx.storage.get("chunks") ?? 0;
    const pieces = Math.ceil(bytes.length / CHUNK);
    const entries = { chunks: pieces, sentAt: Date.now() };
    for (let i = 0; i < pieces; i++) entries[`chunk${i}`] = bytes.slice(i * CHUNK, (i + 1) * CHUNK);
    await this.ctx.storage.put(entries);
    for (let i = pieces; i < old; i++) await this.ctx.storage.delete(`chunk${i}`);
    await this.touch();
    return this.summary();
  }
  async status(ownerHash) {
    if (!await this.isOwner(ownerHash)) return null;
    return this.summary();
  }
  async join(readHash) {
    const owner = await this.ctx.storage.get("ownerHash");
    if (!owner || await this.ctx.storage.get("readHash")) return false;
    await this.ctx.storage.put({ readHash, joinedAt: Date.now() });
    await this.touch();
    return true;
  }
  async read(readHash) {
    const stored = await this.ctx.storage.get("readHash");
    if (!stored || !same(stored, readHash)) return null;
    await this.ctx.storage.put("readAt", Date.now());
    await this.touch();
    const pieces = await this.ctx.storage.get("chunks") ?? 0;
    if (pieces === 0) return { bytes: null, sentAt: 0 };
    const keys = Array.from({ length: pieces }, (_, i) => `chunk${i}`);
    const got = await this.ctx.storage.get(keys);
    const parts = keys.map((k) => got.get(k));
    if (parts.some((p) => !p)) return { bytes: null, sentAt: 0 };
    const total = parts.reduce((n, p) => n + p.length, 0);
    const bytes = new Uint8Array(total);
    let at = 0;
    for (const p of parts) {
      bytes.set(p, at);
      at += p.length;
    }
    return { bytes, sentAt: await this.ctx.storage.get("sentAt") ?? 0 };
  }
  async wipe(hash, who) {
    const stored = await this.ctx.storage.get(who === "owner" ? "ownerHash" : "readHash");
    if (!stored || !same(stored, hash)) return false;
    await this.ctx.storage.deleteAlarm();
    await this.ctx.storage.deleteAll();
    return true;
  }
  async alarm() {
    await this.ctx.storage.deleteAll();
  }
  async isOwner(hash) {
    const stored = await this.ctx.storage.get("ownerHash");
    return !!stored && same(stored, hash);
  }
  async summary() {
    const s = await this.ctx.storage.get(["joinedAt", "readAt", "sentAt"]);
    return {
      joined: !!s.get("joinedAt"),
      joinedAt: s.get("joinedAt") ?? null,
      readAt: s.get("readAt") ?? null,
      sentAt: s.get("sentAt") ?? null
    };
  }
  async touch() {
    await this.ctx.storage.setAlarm(Date.now() + IDLE_WIPE_MS);
  }
};
function stub(env, id) {
  return env.SHARES.get(env.SHARES.idFromName(id));
}
__name(stub, "stub");
function validId(id) {
  return typeof id === "string" && /^[A-Za-z0-9_-]{16,64}$/.test(id);
}
__name(validId, "validId");
function bearer(request) {
  const h = request.headers.get("Authorization") ?? "";
  const m = /^Bearer ([A-Za-z0-9_-]{16,128})$/.exec(h);
  return m ? m[1] : null;
}
__name(bearer, "bearer");
function randomToken(bytes) {
  const b = crypto.getRandomValues(new Uint8Array(bytes));
  return btoa(String.fromCharCode(...b)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
__name(randomToken, "randomToken");
async function sha256(textValue) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(textValue));
  return new Uint8Array(digest);
}
__name(sha256, "sha256");
function same(a, b) {
  const x = a instanceof Uint8Array ? a : new Uint8Array(a);
  const y = b instanceof Uint8Array ? b : new Uint8Array(b);
  return x.length === y.length && crypto.subtle.timingSafeEqual(x, y);
}
__name(same, "same");
function invitePage(id) {
  const store = APP_STORE_URL ? `<p class="small">Don\u2019t have JoshDeets yet? <a href="${APP_STORE_URL}">Get it on the App Store</a>, then come back and tap Open again.</p>` : `<p class="small">Don\u2019t have JoshDeets yet? Ask for an invite to try it, then come back and tap Open again.</p>`;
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
<p class="small">The link works once: after you open it, it\u2019s yours.</p>
<script>
  const hash = location.hash.slice(1);
  const app = 'deets://join/${id}' + (hash ? '#' + hash : '');
  document.getElementById('open').href = app;
  const name = new URLSearchParams(hash).get('n');
  if (name) document.getElementById('title').textContent = name.slice(0, 40) + ' shared their Deets';
<\/script>
</body></html>`;
  return new Response(html, {
    status: 200,
    headers: { ...noStore(), "Content-Type": "text/html; charset=utf-8", "Referrer-Policy": "no-referrer" }
  });
}
__name(invitePage, "invitePage");
var ICON = (() => {
  const rows = [[42, 60, 0, 60, 27], [60, 0, 42, 27, 60], [27, 42, 60, 0, 42], [0, 60, 27, 42, 60], [60, 27, 0, 60, 42]];
  const colors = ["#FF4D1A", "#F0A000", "#0FA855", "#2F6BFF", "#8A4DFF"];
  const dots = rows.flatMap((row, i) => row.map((r, j) => `<circle cx="${232 + 140 * j}" cy="${232 + 140 * i}" r="${r || 13}" fill="${r ? colors[i] : "#D4D4D4"}"/>`)).join("");
  return `<svg class="icon" viewBox="0 0 1024 1024" aria-hidden="true"><rect width="1024" height="1024" rx="230" fill="#fff"/>${dots}</svg>`;
})();
function contact(env) {
  const c = String(env.SUPPORT_CONTACT ?? "").trim();
  const safe = c.replace(/[&<>"']/g, (ch) => `&#${ch.charCodeAt(0)};`);
  if (/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(c)) return `Email <a href="mailto:${safe}">${safe}</a>.`;
  if (/^https:\/\/\S+$/.test(c)) return `<a href="${safe}">${safe}</a>`;
  return c ? safe : "Contact details are on their way.";
}
__name(contact, "contact");
function sitePage(env, key) {
  const page = key ? PAGES[key] : null;
  const store = APP_STORE_URL ? `<p><a class="button" href="${APP_STORE_URL}">Get it on the App Store</a></p>` : "";
  const body = page ? page.body.replace("<p>{{contact}}</p>", `<p>${contact(env)}</p>`) : `<div class="hero">${ICON}<h1>JoshDeets</h1></div>
<p class="lede">Drinks, meditation, sleep, activity and weight, each against plans you set. Your year in dots, on your iPhone.</p>${store}`;
  const nav = [["privacy", "Privacy"], ["terms", "Terms"], ["support", "Support"]].map(([k, label]) => `<a href="/${k}"${k === key ? ' aria-current="page"' : ""}>${label}</a>`).join("");
  const html = `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${page ? page.title : "JoshDeets"}</title>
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
${page ? `<header><a href="/">${ICON}JoshDeets</a></header>` : ""}
<main>
${body}
</main>
<footer>${nav}</footer>
</body></html>`;
  return new Response(html, {
    status: 200,
    headers: { "Cache-Control": "public, max-age=300", "Content-Type": "text/html; charset=utf-8" }
  });
}
__name(sitePage, "sitePage");
function noStore() {
  return { "Cache-Control": "no-store" };
}
__name(noStore, "noStore");
function json(status, body) {
  return new Response(JSON.stringify(body), { status, headers: { ...noStore(), "Content-Type": "application/json" } });
}
__name(json, "json");
function text(status, message) {
  return new Response(message, { status, headers: { ...noStore(), "Content-Type": "text/plain; charset=utf-8" } });
}
__name(text, "text");

// ../../../../../root/.npm/_npx/c943b712072b77c4/node_modules/wrangler/templates/middleware/middleware-ensure-req-body-drained.ts
var drainBody = /* @__PURE__ */ __name(async (request, env, _ctx, middlewareCtx) => {
  try {
    return await middlewareCtx.next(request, env);
  } finally {
    try {
      if (request.body !== null && !request.bodyUsed) {
        const reader = request.body.getReader();
        while (!(await reader.read()).done) {
        }
      }
    } catch (e) {
      console.error("Failed to drain the unused request body.", e);
    }
  }
}, "drainBody");
var middleware_ensure_req_body_drained_default = drainBody;

// ../../../../../root/.npm/_npx/c943b712072b77c4/node_modules/wrangler/templates/middleware/middleware-miniflare3-json-error.ts
function reduceError(e) {
  return {
    name: e?.name,
    message: e?.message ?? String(e),
    stack: e?.stack,
    cause: e?.cause === void 0 ? void 0 : reduceError(e.cause)
  };
}
__name(reduceError, "reduceError");
var jsonError = /* @__PURE__ */ __name(async (request, env, _ctx, middlewareCtx) => {
  try {
    return await middlewareCtx.next(request, env);
  } catch (e) {
    const error = reduceError(e);
    const body = JSON.stringify(error);
    const headers = {
      "Content-Type": "application/json",
      "MF-Experimental-Error-Stack": "true"
    };
    const encoded = encodeURIComponent(body);
    if (encoded.length <= 8192) {
      headers["MF-Experimental-Error-Stack-Payload"] = encoded;
    }
    return new Response(body, { status: 500, headers });
  }
}, "jsonError");
var middleware_miniflare3_json_error_default = jsonError;

// .wrangler/tmp/bundle-VK7tKV/middleware-insertion-facade.js
var __INTERNAL_WRANGLER_MIDDLEWARE__ = [
  middleware_ensure_req_body_drained_default,
  middleware_miniflare3_json_error_default
];
var middleware_insertion_facade_default = src_default;

// ../../../../../root/.npm/_npx/c943b712072b77c4/node_modules/wrangler/templates/middleware/common.ts
var __facade_middleware__ = [];
function __facade_register__(...args) {
  __facade_middleware__.push(...args.flat());
}
__name(__facade_register__, "__facade_register__");
function __facade_invokeChain__(request, env, ctx, dispatch, middlewareChain) {
  const [head, ...tail] = middlewareChain;
  const middlewareCtx = {
    dispatch,
    next(newRequest, newEnv) {
      return __facade_invokeChain__(newRequest, newEnv, ctx, dispatch, tail);
    }
  };
  return head(request, env, ctx, middlewareCtx);
}
__name(__facade_invokeChain__, "__facade_invokeChain__");
function __facade_invoke__(request, env, ctx, dispatch, finalMiddleware) {
  return __facade_invokeChain__(request, env, ctx, dispatch, [
    ...__facade_middleware__,
    finalMiddleware
  ]);
}
__name(__facade_invoke__, "__facade_invoke__");

// .wrangler/tmp/bundle-VK7tKV/middleware-loader.entry.ts
var __Facade_ScheduledController__ = class ___Facade_ScheduledController__ {
  constructor(scheduledTime, cron, noRetry) {
    this.scheduledTime = scheduledTime;
    this.cron = cron;
    this.#noRetry = noRetry;
  }
  scheduledTime;
  cron;
  static {
    __name(this, "__Facade_ScheduledController__");
  }
  #noRetry;
  noRetry() {
    if (!(this instanceof ___Facade_ScheduledController__)) {
      throw new TypeError("Illegal invocation");
    }
    this.#noRetry();
  }
};
function wrapExportedHandler(worker) {
  if (__INTERNAL_WRANGLER_MIDDLEWARE__ === void 0 || __INTERNAL_WRANGLER_MIDDLEWARE__.length === 0) {
    return worker;
  }
  for (const middleware of __INTERNAL_WRANGLER_MIDDLEWARE__) {
    __facade_register__(middleware);
  }
  const fetchDispatcher = /* @__PURE__ */ __name(function(request, env, ctx) {
    if (worker.fetch === void 0) {
      throw new Error("Handler does not export a fetch() function.");
    }
    return worker.fetch(request, env, ctx);
  }, "fetchDispatcher");
  return {
    ...worker,
    fetch(request, env, ctx) {
      const dispatcher = /* @__PURE__ */ __name(function(type, init) {
        if (type === "scheduled" && worker.scheduled !== void 0) {
          const controller = new __Facade_ScheduledController__(
            Date.now(),
            init.cron ?? "",
            () => {
            }
          );
          return worker.scheduled(controller, env, ctx);
        }
      }, "dispatcher");
      return __facade_invoke__(request, env, ctx, dispatcher, fetchDispatcher);
    }
  };
}
__name(wrapExportedHandler, "wrapExportedHandler");
function wrapWorkerEntrypoint(klass) {
  if (__INTERNAL_WRANGLER_MIDDLEWARE__ === void 0 || __INTERNAL_WRANGLER_MIDDLEWARE__.length === 0) {
    return klass;
  }
  for (const middleware of __INTERNAL_WRANGLER_MIDDLEWARE__) {
    __facade_register__(middleware);
  }
  return class extends klass {
    #fetchDispatcher = /* @__PURE__ */ __name((request, env, ctx) => {
      this.env = env;
      this.ctx = ctx;
      if (super.fetch === void 0) {
        throw new Error("Entrypoint class does not define a fetch() function.");
      }
      return super.fetch(request);
    }, "#fetchDispatcher");
    #dispatcher = /* @__PURE__ */ __name((type, init) => {
      if (type === "scheduled" && super.scheduled !== void 0) {
        const controller = new __Facade_ScheduledController__(
          Date.now(),
          init.cron ?? "",
          () => {
          }
        );
        return super.scheduled(controller);
      }
    }, "#dispatcher");
    fetch(request) {
      return __facade_invoke__(
        request,
        this.env,
        this.ctx,
        this.#dispatcher,
        this.#fetchDispatcher
      );
    }
  };
}
__name(wrapWorkerEntrypoint, "wrapWorkerEntrypoint");
var WRAPPED_ENTRY;
if (typeof middleware_insertion_facade_default === "object") {
  WRAPPED_ENTRY = wrapExportedHandler(middleware_insertion_facade_default);
} else if (typeof middleware_insertion_facade_default === "function") {
  WRAPPED_ENTRY = wrapWorkerEntrypoint(middleware_insertion_facade_default);
}
var middleware_loader_entry_default = WRAPPED_ENTRY;
export {
  Share,
  __INTERNAL_WRANGLER_MIDDLEWARE__,
  middleware_loader_entry_default as default
};
//# sourceMappingURL=index.js.map
