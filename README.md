# Deets

A minimal iPhone app for counting drinks against a yearly plan, in WHO standard drinks
(1 standard drink = 10 g of pure alcohol). Named for Deets, the tracker in *Lonesome Dove*.

- **Today**: the last 7 days, last 30 days and year to date, each against its share of the plan.
- **Log a drink**: The Usual (your three most-logged drinks, one tap each) or any beer, wine,
  cocktail or shot with its own size and strength, for today, the last two days, or any earlier day.
- **Settings**: the year's plan, units, DrinkControl import, CSV export.
- Data stays on the phone and syncs through your own iCloud (SwiftData + CloudKit). No server, no account.
- History and Trends are next.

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
- A window's plan is the yearly plan spread evenly (`plan × days ÷ days in year`).
- **Year to date** counts finished days, plus today once something is logged today.
- **Projection** = year to date + the last 13 weeks' daily average × the days left.
- Dot sizes are relative to your own range: smallest drinking day → smallest dot,
  ~95th-percentile day → largest. Area, not width, grows with the amount.
- Days with nothing logged are dry.
