// Deets' Oura sign-in helper, a Cloudflare Worker.
//
// Oura only gives long-lasting connections (refresh tokens) to apps that keep a client secret, and
// a secret inside an iPhone app isn't safe. This Worker holds the secret and does the two steps that
// need it: trading the one-time sign-in code for tokens, and renewing them. It stores nothing and
// logs nothing. Sleep data never passes through it: the app reads Oura's API directly.
//
// Routes
//   GET  /                 a plain "it's running" page
//   GET  /oura/start       sends the browser on to Oura's sign-in page (the app opens this)
//   GET  /oura/callback    Oura sends the browser back here; we pass the code on to deets://oura
//   POST /oura/token       { code }           → Oura's token response (access + refresh token)
//   POST /oura/refresh     { refresh_token }  → Oura's token response (a new pair; the old refresh token stops working)
//
// Secrets (set by .github/workflows/oura-server.yml): OURA_CLIENT_ID, OURA_CLIENT_SECRET.

const AUTHORIZE = 'https://cloud.ouraring.com/oauth/authorize';
const TOKEN = 'https://api.ouraring.com/oauth/token';
// daily: sleep, readiness and activity summaries. heartrate: heart rate. personal: age and the like,
// which Oura's sleep score depends on being set; Deets doesn't read it.
const SCOPES = 'daily heartrate personal';
const APP_CALLBACK = 'deets://oura';

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const callback = `${url.origin}/oura/callback`;

    if (!env.OURA_CLIENT_ID || !env.OURA_CLIENT_SECRET) {
      return text(503, 'The Oura app ID and secret aren’t set up yet.');
    }

    if (request.method === 'GET' && url.pathname === '/') {
      return text(200, 'Deets sign-in helper for Oura. Nothing to see here.');
    }

    if (request.method === 'GET' && url.pathname === '/oura/start') {
      const state = url.searchParams.get('state') ?? '';
      if (!/^[A-Za-z0-9_-]{16,128}$/.test(state)) return text(400, 'Missing or odd state.');
      const to = new URL(AUTHORIZE);
      to.search = new URLSearchParams({
        response_type: 'code',
        client_id: env.OURA_CLIENT_ID,
        redirect_uri: callback,
        scope: SCOPES,
        state,
      }).toString();
      return redirect(to.toString());
    }

    if (request.method === 'GET' && url.pathname === '/oura/callback') {
      // Hand whatever Oura sent (a code, or an error such as access_denied) back to the app.
      const back = new URL(APP_CALLBACK);
      for (const key of ['code', 'state', 'error', 'error_description']) {
        const value = url.searchParams.get(key);
        if (value) back.searchParams.set(key, value.slice(0, 512));
      }
      return redirect(back.toString());
    }

    if (request.method === 'POST' && url.pathname === '/oura/token') {
      const body = await json(request);
      if (typeof body?.code !== 'string' || body.code.length > 512) return text(400, 'Missing code.');
      return exchange(env, { grant_type: 'authorization_code', code: body.code, redirect_uri: callback });
    }

    if (request.method === 'POST' && url.pathname === '/oura/refresh') {
      const body = await json(request);
      if (typeof body?.refresh_token !== 'string' || body.refresh_token.length > 2048) return text(400, 'Missing refresh token.');
      return exchange(env, { grant_type: 'refresh_token', refresh_token: body.refresh_token });
    }

    return text(404, 'Not found.');
  },
};

async function exchange(env, params) {
  const response = await fetch(TOKEN, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded', Accept: 'application/json' },
    body: new URLSearchParams({ ...params, client_id: env.OURA_CLIENT_ID, client_secret: env.OURA_CLIENT_SECRET }),
  });
  // Pass Oura's answer through as it is (tokens on success, its error otherwise). Never cached.
  return new Response(await response.text(), {
    status: response.status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });
}

async function json(request) {
  const length = Number(request.headers.get('Content-Length') ?? 0);
  if (length > 8192) return null;
  try {
    return await request.json();
  } catch {
    return null;
  }
}

function redirect(location) {
  // A plain link too, in case a browser won't follow a redirect to the app on its own.
  const safe = location.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;');
  return new Response(`<!doctype html><meta charset="utf-8"><a href="${safe}">Continue</a>`, {
    status: 302,
    headers: { Location: location, 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' },
  });
}

function text(status, message) {
  return new Response(message, { status, headers: { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' } });
}
