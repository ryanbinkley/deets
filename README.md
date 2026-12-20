# Deets

A minimal iPhone app for counting drinks against a plan, in WHO standard drinks
(1 standard drink = 10 g of pure alcohol). Named for Deets, the tracker in *Lonesome Dove*.

- **First launch**: a few questions answered in your own words, read on the phone by Apple
  Intelligence (or a simpler built-in reader) into a typical week you can check and nudge. Then a
  plan: **step by step** (more dry days, a lighter biggest day, fewer drinks a week, each at its own
  pace), **clear rules** (dry days, dry weeks, dry months, a daily limit, and rules in your own words),
  or **maintain** (your usual week as one line, so drifting higher shows).
- **Today**: on a plan, the last 7 days and the time since the start against it, the current step or
  your rules, and what you said you want. Without one, the last 7 days, last 30 days and year to date.
- **Log a drink**: The Usual (your three most-logged drinks, one tap each) or any beer, wine,
  cocktail or shot with its own size and strength, for today, the last two days, or any earlier day.
  **Dry day** marks the chosen day as one without drinks and closes the panel; it shows on Today,
  in History and in check-ins. Tapping it again on a marked day takes the mark off.
- **History** and **Trends**: every day, and the year against the plan with a projection. Today,
  History and Trends are named along the top of **Drinks**; swipe or tap between them. Drinks opens
  on History; after making or changing a plan, on Today.
- **A year of dots** (History, Sessions, Nights, Days, Weigh-ins): tap or drag across it to pick a
  day. The day's main number (drinks, minutes, sleep score, steps, weight) sits big in the
  bottom-left corner, where a right thumb on the dots doesn't cover it, with the rest of the day
  just above it.
- **Meditate**: a year of meditation sessions read from Apple Health (Mindful Minutes, which TM and
  most meditation apps write): a small violet dot for one session, a bigger one for two, blank for a
  missed day. Tap or drag for a day's sessions. An optional plan: sessions or minutes a month or a year,
  with how far ahead or behind an even pace. **Trend** is the year's running total (hours, or sessions
  on a sessions plan) against the plan's line, projected to Dec 31 at the last 13 weeks' pace, with
  each week's bars, like Drinks' Trends. Read only, kept in memory, never copied to iCloud.
  Settings → Sections hides it.
- **Sleep**: progress against four plans (sleep score, deep + REM, efficiency and lowest heart
  rate), each a number for the week's average to reach: a week (Monday night to Sunday night) is on
  plan when its average gets there. **Nights** is a year of dots sized by sleep score, blue at the
  plan's number or higher, with the weeks on plan this year and each month's average; **Trend** has
  the same period buttons as Weight: **Week** and **Month** are a bar a night (Month with a line
  where each week starts and every night's date, 11/23, standing up underneath), **Year** weekly
  averages and **All time** monthly averages since the first night (finished weeks and months
  only). Plans suggest the weekly average reached in 9 of the last 12 weeks. Heart rate's chart comes
  last and hangs from the top, since lower is better: on every chart, above the dashed line is good. Nights come from Apple
  Health (Oura, Apple Watch or any sleep app); **Connect Oura** (optional) adds the sleep score from
  the Oura account; see `docs/OURA_SETUP.md`. Read only. A copy stays on the iPhone so Sleep opens at
  once and only new nights are fetched: locked while the phone is locked, left out of iCloud backups,
  and the Oura part deleted when Oura is disconnected.
- **Activity**: from Apple Health, where the Apple Watch writes it. **Days** is a year of green
  dots, one per active day: a strength workout, 10,000 steps or more, or going over 150 bpm. A dot
  is bigger for a harder day: the effort you rated the workout on the Watch (iOS 18 and later), more
  steps, or a higher top heart rate. Above them: active days this year, this week against the plans,
  and the picked day's strength minutes, steps and top heart rate. **Trend** has three weekly plans
  (3 strength sessions, 60,000 steps on average, 8 times over 150 bpm) with the same period buttons:
  **Week** and **Month** are the running total a day at a time against the pace to the period's
  number, **Year** a bar a finished week and **All time** a bar a finished month (a week's worth on
  average). **Plans** sets the numbers, the heart rate and the active-day steps, and with Oura
  connected shows the Oura activity score that marks about as many days this year as the active
  days do, and how many are the same days (read from Oura when Plans opens, not kept). Read only; a
  copy stays on the iPhone like Sleep's. Pull either page down to read Apple Health again.
- **Weight**: weight and body fat from Apple Health (Withings Health Mate, or any scale, writes
  there). **Weigh-ins** is a year of marigold dots, one per weigh-in, bigger for heavier days across
  your usual range (tap the legend to set it), with each month's average; **Trend** is weight and
  body fat over a week or a month (each weigh-in), a year, all time or the plan (weekly averages),
  each with a straight trend line. Pull either page down to read Apple Health again. An optional plan: a goal weight by a date (a straight line from where you were)
  or to stay at or under, or to be at or under on a share of the days you weigh in (75% to start;
  Weigh-ins shows the last 30 days against it), and body fat to stay at or under. Read only; a copy stays on the iPhone
  like Sleep's. A note shows when nothing new has come from Health for a few days.
- **Sections** each have a color, a step off the primaries: drinks tangerine `#FF4D1A`, meditation
  violet `#8A4DFF`, sleep cobalt `#2F6BFF`, activity green `#0FA855` (`#1FD173` dark; `#0A8040` for
  small text on white), weight marigold `#F0A000` (`#FFB627` dark).
- **Settings**: make a new plan, the year's plan, units, DrinkControl import, CSV export.
- **Sharing** (Settings › Sharing): let accountability partners see your Deets, read-only, with all
  history. Invite as many people as you like, each with their own switches for Drinks, Meditate,
  Sleep, Activity and Weight; stop sharing any time. Each partner's copy is compressed and sealed
  (ChaCha20-Poly1305) with a key only their iPhone has: it travels in the invite link after the
  "#", so the sharing server (`server/share`) only ever holds bytes it can't open. Invite links work
  once. Updates go out on opening Deets, after logging, and in the background when Apple Health gets
  new data (HealthKit background delivery) or every few hours (background refresh), once the phone
  is unlocked. The partner taps the link and Deets shows the shared sections in the usual screens,
  with nothing that edits; someone who only follows never sees first launch. See `docs/SHARING.md`.
- Data stays on the phone and syncs through your own iCloud (SwiftData + CloudKit). No account. The
  servers are the optional Oura sign-in helper (`server/oura`), which handles sign-in and sees no
  data, and the sharing server (`server/share`), which holds only sealed copies for partners.

## How it's built

| Path | What |
|---|---|
| `DeetsCore/` | Swift package with all the math: standard drinks, plan windows, projection, The Usual, dot sizes, DrinkControl import. Tested on Linux and macOS. |
| `Deets/` | The SwiftUI app. |
| `DeetsUITests/` | Walks the main screens on demo data and saves screenshots. |
| `project.yml` | XcodeGen spec; the Xcode project is generated in CI and never committed. |
| `.github/workflows/ci.yml` | Core tests → simulator build, UI test and screenshots → TestFlight upload (on `main`). |
| `server/oura/` | The Oura sign-in helper, a Cloudflare Worker deployed by `.github/workflows/oura-server.yml`. |
| `server/share/` | The sharing server, a Cloudflare Worker with a Durable Object per share, deployed by `.github/workflows/share-server.yml`. |
| `docs/APPLE_SETUP.md` | One-time Apple and GitHub setup, doable from an iPad. |
| `docs/OURA_SETUP.md` | One-time Cloudflare and Oura setup for Connect Oura. |
| `docs/SHARING.md` | How sharing with partners works, end to end. |

No Mac is needed: GitHub's macOS runners build, test, sign and upload.

### Rules worth knowing

- **Over plan** means over *as displayed*: "19.2 of 19.2" is a tie and stays black.
- Without a drinking plan, a window's plan is the yearly plan spread evenly (`plan × days ÷ days in year`).
- **Meditation days**: sessions count on the day they start. Sessions that overlap (the same sitting
  saved twice) count once. Missed days start from January 1 or the first session ever, whichever is
  later, and today is never missed. A plan's pace is measured from the start of today, so the morning
  isn't "behind".
- **Sleep nights** run noon to noon and are named for the evening they start (to bed at 1 am is still
  the night before). Each night keeps its main sleep from one source, the one with the most sleep, so
  a nap or a second device never adds up. Where the Oura account has the night, its numbers win.
- **Weigh-ins**: a day's weigh-in is its first weight (mornings are steadiest), with the body fat
  reading nearest it that day. Weeks run Monday to Sunday. "Under the plan's pace" compares the
  latest weigh-in with where the plan's line is that day; a year's change is its last week's average
  against its first.
- **Weight dots**: the smallest dot at the bottom of your usual range, the largest at its top and
  above, area growing in between; under the range, just a point. Until you set it, the usual range is
  the 10th to 90th percentile of the last year's weigh-ins, widened to whole 5 lb (2.5 kg) and at
  least 10 lb (5 kg) across.
- **Weight trend line**: the least-squares straight line through the stretch's weigh-ins, drawn from
  the first to the last; its slope is shown a week (Week, Month) or a month (longer stretches).
- **Times over 150**: each time the heart rate goes over the plan's number counts once, however long
  it stays there; readings over it less than a minute apart are the same time. Only readings over
  it are read from Health, a month at a time. The max heart rate plan counts from the week Activity
  was first opened, since older data won't have it; earlier weeks show grey and aren't held to it.
- **Rowing sprints**: until a heart rate monitor can tell, a rowing workout of 2 minutes or less
  counts as one time over 150, through Jan 15, 2027 (Plans can turn it off, or on for another 30
  days). A sprint with a reading over 150 within a minute of it isn't counted again; a day that
  only a sprint made active gets a middle-sized dot.
- **Activity days**: steps are Health's daily total (iPhone and Watch counted once); strength is
  traditional and functional strength workouts, on the day they start. An effort score belongs to
  the workout it overlaps, or one that ended up to three hours before it; a rating beats the
  Watch's estimate. Weeks run Monday to Sunday.
- **Step plans wait for you**: a week that goes over holds the plan where it is for another week.
- **Year to date** counts finished days, plus today once something is logged today.
- **Projection** = year to date + the last 13 weeks' daily average × the days left.
- Dot sizes are relative to your own range: smallest drinking day → smallest dot,
  ~95th-percentile day → largest. Area, not width, grows with the amount.
- Days with nothing logged are dry. Marking one with **Dry day** shows it as checked (Dry ✓);
  logging a drink on it takes the mark off. Marks are stored as check-in answers, so they sync
  without a schema change.
