# Deets: notes for Codex

A public iPhone app (SwiftUI) for counting drinks against a plan. Logic lives in the `DeetsCore` Swift
package (tested on Linux in CI); the app is in `Deets/`, sync uses CloudKit (`CloudKit/`), and `server/oura`
connects to the Oura ring API. See `README.md`.

You review code here; Claude Code and the owner write it. Report problems, don't fix them, unless a
person asks you to.

## Review guidelines

These apply to every review of this repository, on a pull request or in the weekly audit.

- Flag only problems that matter: security holes, wrong results, lost or corrupted data, crashes,
  unhandled failures, and important logic with no test. Every comment names the file and line and says
  how it goes wrong.
- Do not comment on formatting, naming, style or personal preference.
- Treat as serious: secrets or API keys in code, logs or commits; missing auth checks; user input reaching
  SQL, shell commands or HTML unescaped; personal data sent anywhere new.
- Most of this code is written by an AI coding agent (Claude). Watch for its typical slips: code that looks
  finished but is never called, the same logic written twice and drifting apart, errors caught and silently
  ignored, and tests that pass without checking anything.
- Be brief. If nothing is wrong, say so.

## What matters most in this project

- Health data is personal: it stays on the phone and in the user's own iCloud. Flag anything that logs it,
  sends it to a third party or puts it in analytics.
- Oura tokens and any server secrets: never in the app bundle, the repository or logs.
- Counting and plan math in `DeetsCore` (standard drinks, dates across time zones and daylight saving,
  week boundaries): wrong numbers here are the worst kind of bug.
- CloudKit schema changes that would break existing users' data.

## Ignore

- Screenshots, `docs/`, and Xcode project settings generated from `project.yml`.
