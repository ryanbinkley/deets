# Deets

A minimal iPhone app for counting drinks against a plan, in WHO standard drinks
(1 standard drink = 10 g of pure alcohol). Named for Deets, the tracker in *Lonesome Dove*.

- **First launch**: a few questions answered in your own words, read on the phone by Apple
  Intelligence (or a simpler built-in reader) into a typical week you can check and nudge. Then a
  plan: **step by step** (more dry days, a lighter biggest day, fewer drinks a week, each at its own
  pace), **clear rules** (dry days, dry weeks, dry months, a daily limit, and rules in your own words),
  or **keep it steady** (your usual week as one line, so drifting higher shows).
- **Today**: on a plan, the last 7 days and the time since the start against it, the current step or
  your rules, and what you said you want. Without one, the last 7 days, last 30 days and year to date.
- **Log a drink**: The Usual (your three most-logged drinks, one tap each) or any beer, wine,
  cocktail or shot with its own size and strength, for today, the last two days, or any earlier day.
- **History** and **Trends**: every day, and the year against the plan with a projection.
- **Settings**: make a new plan, the year's plan, units, DrinkControl import, CSV export.
- Data stays on the phone and syncs through your own iCloud (SwiftData + CloudKit). No server, no account.

## How it's built

| Path | What |
|---|---|
| `DeetsCore/` | Swift package with all the math: standard drinks, plan windows, projection, The Usual, dot sizes, DrinkControl import. Tested on Linux and macOS. |
| `Deets/` | The SwiftUI app. |
| `DeetsUITests/` | Walks the main screens on demo data and saves screenshots. |
| `project.yml` | XcodeGen spec; the Xcode project is generated in CI and never committed. |
| `.github/workflows/ci.yml` | Core tests → simulator build, UI test and screenshots → TestFlight upload (on `main`). |
| `docs/APPLE_SETUP.md` | One-time Apple and GitHub setup, doable from an iPad. |

No Mac is needed: GitHub's macOS runners build, test, sign and upload.

### Rules worth knowing

- **Over plan** means over *as displayed*: "19.2 of 19.2" is a tie and stays black.
- Without a drinking plan, a window's plan is the yearly plan spread evenly (`plan × days ÷ days in year`).
- **Step plans wait for you**: a week that goes over holds the plan where it is for another week.
- **Year to date** counts finished days, plus today once something is logged today.
- **Projection** = year to date + the last 13 weeks' daily average × the days left.
- Dot sizes are relative to your own range: smallest drinking day → smallest dot,
  ~95th-percentile day → largest. Area, not width, grows with the amount.
- Days with nothing logged are dry.
