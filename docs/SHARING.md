# Sharing with partners

Deets can show your stats to accountability partners, read-only. This is how it works.

## For you (the owner)

1. **Settings › Sharing › Invite someone.** Type their name (for your list) and yours (what they'll
   see), pick what they can see, then **Make an invite link** and send it (Messages, Mail…).
2. Each partner has their own switches for Drinks, Meditate, Sleep, Activity and Weight. Change them
   any time from their row; the next update leaves out what you've turned off.
3. **Stop sharing** deletes their copy from the server, and their Deets says you've stopped.

Updates go out:

- when you open Deets, and after you log a drink;
- when Apple Health gets something new (sleep from the Oura app, a workout, a weigh-in, mindful
  minutes, or steps at most hourly): iOS wakes Deets in the background;
- every few hours otherwise, when iOS allows a background refresh.

Apple Health can't be read while the iPhone is locked, so a background update waits for the next
unlock. Deets never sends an empty copy in place of a full one: if a section that's been read before
doesn't load (say the phone locked part-way), nothing is sent until it does.

## For them (the partner)

They tap the link on their iPhone. It opens a small page with **Open in Deets**, which hands the link
to the app. Deets claims the invite (it then stops working for anyone else), fetches your copy and
shows it in the usual screens, with nothing that edits. Someone who only follows never sees the
first-launch questions; **More › Track your own** starts them. If they track too, your Deets is in
their Settings › Sharing, and opens over theirs.

## Under the hood

- **Snapshot** (`DeetsCore/Sharing.swift`): every drink and check-in, the drinking plans, meditation
  sessions, each night's sleep numbers (Oura merged in, stage-by-stage detail left out), activity
  days, weigh-ins, and each section's plan as the same JSON the app keeps in its settings.
- **Sealing** (`Deets/Model/Sharing.swift`): the snapshot is filtered to that partner's sections,
  compressed (LZFSE) and sealed with ChaCha20-Poly1305 using a 256-bit key made for that partner.
  Their invite link is `https://<server>/j/<id>#k=<key>&n=<your name>`; the part after `#` never
  reaches a server.
- **Server** (`server/share`, a Cloudflare Worker with one Durable Object per share): creating a share
  returns an owner token; joining returns a read token, once. The owner's token can send and stop;
  the partner's can read and leave. Only SHA-256 hashes of tokens are stored. Sealed copies are kept
  in 1 MB pieces. A share untouched for a year is wiped. No logs.
- **On the partner's iPhone** (`Deets/Model/Following.swift`): the read token and key are in the
  Keychain (this device only); the last sealed copy is kept with complete file protection, out of
  backups. To draw it, Deets fills a separate set of the Health stores, an in-memory store for the
  drinks and a settings suite for the plans, and marks the screens read-only.
- **Background** (`Deets/Model/ShareBackground.swift`): HealthKit observer queries with background
  delivery (the `healthkit.background-delivery` entitlement) and a `BGAppRefreshTask`
  (`deets.share.refresh`).

## Deploying the server

`.github/workflows/share-server.yml` deploys it with the same Cloudflare secrets as the Oura helper
(`CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`) whenever `server/share` changes on `main`, or by
hand from Actions. It then checks create, send, join, read and stop sharing against the live server.
The app finds it through `DEETS_SHARE_HOST` in `Config/Deets.xcconfig`.

## Not yet

- Notifications for partners (a Monday recap, or a week that ended off plan) need a push key from
  the Apple developer account.
- Once Deets is in the App Store, the invite page gets a link to it (`APP_STORE_URL` in the server).
