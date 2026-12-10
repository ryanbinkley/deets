# Connecting Deets to Oura

Deets reads sleep from Apple Health on its own. Connecting Oura adds the numbers Oura keeps to itself
(sleep score, restfulness, HRV). Oura only gives a lasting connection to an app with a server that
keeps a secret, so Deets has a tiny one: `server/oura`, a Cloudflare Worker that handles sign-in and
nothing else (no data, no logs). This is the one-time setup, all doable from an iPad.

## 1. Cloudflare (free)

1. Go to **dash.cloudflare.com** and sign up (the Free plan).
2. In the left menu open **Compute (Workers)** › **Workers & Pages**. The first time, Cloudflare asks
   you to pick a **workers.dev subdomain**. Pick something short and not personal, such as
   `deets-app`. The helper will live at `https://deets-oura.<subdomain>.workers.dev`.
3. Copy your **Account ID**: it's on the right of the Workers & Pages page (or under the account name
   on the home page, **⋯ › Copy account ID**).
4. Make an access key for GitHub: top right **profile icon › My Profile › API Tokens › Create Token**,
   use the **Edit Cloudflare Workers** template, under **Account Resources** pick your account, under
   **Zone Resources** leave **All zones**, then **Continue to summary › Create Token**. Copy the token
   (it's shown once).

## 2. Oura

1. Go to **cloud.ouraring.com/oauth/applications** (Oura's developer site) and sign in with your
   Oura account.
2. **New Application**, and fill in:
   - **Name**: Deets · **Description**: Drink, meditation and sleep tracker for iPhone.
   - **Contact email**: yours. **Website**: `https://github.com/ryanbinkley/deets`
   - **Privacy policy**: `https://github.com/ryanbinkley/deets/blob/main/docs/PRIVACY.md`
   - **Terms of service**: `https://github.com/ryanbinkley/deets/blob/main/docs/TERMS.md`
   - **Redirect URI**: `https://deets-oura.<subdomain>.workers.dev/oura/callback` (your subdomain
     from step 1.2)
   - **Scopes**: daily, heartrate, personal (tick more if the form wants; Deets asks for these three).
3. Save. Oura shows a **Client ID** and a **Client Secret**. Keep the page open for step 3.

New Oura apps can connect up to 10 people until Oura approves them. That's enough for testing;
apply for approval from the same page before the App Store launch.

## 3. GitHub

In the Deets repository: **Settings › Secrets and variables › Actions › New repository secret**,
four times:

| Name | Value |
|---|---|
| `CLOUDFLARE_API_TOKEN` | the token from step 1.4 |
| `CLOUDFLARE_ACCOUNT_ID` | the Account ID from step 1.3 |
| `OURA_CLIENT_ID` | Oura's Client ID |
| `OURA_CLIENT_SECRET` | Oura's Client Secret |

Never paste these anywhere else (not in chat, not in a file).

## 4. Put the helper online

**Actions › Oura sign-in helper › Run workflow** (on `main`). When it's green, its summary shows the
helper's address. Opening `https://deets-oura.<subdomain>.workers.dev/` in Safari should say
"Deets sign-in helper for Oura".

Then set `DEETS_OURA_HOST = deets-oura.<subdomain>.workers.dev` in `Config/Deets.xcconfig` (it isn't
a secret) and the next TestFlight build shows **Connect Oura** in Sleep and Settings.

## How it works

1. Connect Oura opens `/oura/start`, which sends you to Oura's sign-in page.
2. Oura sends you back to `/oura/callback` with a one-time code, which goes straight back to Deets.
3. Deets sends the code to `/oura/token`; the helper adds the secret, asks Oura for access, and hands
   it to Deets, which keeps it in the iPhone's Keychain.
4. When access runs out, Deets asks `/oura/refresh` for a new one the same way.
5. Sleep data comes from Oura's API straight to the phone. The helper never sees it.
