# Tester answers

While Deets is in testing, every tester's first launch is shared: their answers, how Deets read them
(and whether Apple Intelligence or the built-in reader did it), what they corrected, and the plan
suggested next to the plan they started. It's for tuning how Deets reads people. Sharing is part of
testing; testers are told up front, and the reading screen and Settings → Testing say so.

- **Testing builds only.** CI builds TestFlight uploads with `DEETS_TESTING=YES`
  (`.github/workflows/ci.yml`). When Deets goes to the App Store, set it to `NO`: the note on the
  reading screen and Settings → Testing disappear, and nothing is sent.
- **Not linked to a name.** Each phone gets a random tester ID.
- **Stored in the app's public iCloud database** (record type `OnboardingLog`). Testers can only
  read their own; the `DeetsDeveloper` role reads all of them.
- **Waits on the phone** until it's sent, so nothing is lost before the setup below is done.

## Reading them

In a TestFlight build, open Settings and press and hold the word **Settings** for a second and a half.
**Tester answers** lists every shared first launch, newest first. Tap one to see each answer with
Deets' reading under it. **Export** saves them all as a JSON file to send to Claude for tuning.

## One-time iCloud setup

This also turns on iCloud sync, which needs the same schema in Production.

1. **Make a CloudKit management token.** At icloud.developer.apple.com, open CloudKit Console, then
   your account menu (top right) → **Manage Tokens** → **+** → name it `Deets CI`, type
   **Management** → Create, and copy the token. Don't paste it anywhere but the next step.
2. **Save it in GitHub.** The repository → Settings → Secrets and variables → Actions →
   **New repository secret**: name `CLOUDKIT_MANAGEMENT_TOKEN`, value the token.
3. **Load the schema.** Actions → **CloudKit schema** → Run workflow (or ask Claude to run it). It
   loads `CloudKit/schema.ckdb` into the Development environment: the sync record types, the
   `OnboardingLog` record type and the `DeetsDeveloper` role.
4. **Deploy it.** CloudKit Console → CloudKit Database → container **iCloud.Com.ryanbinkley.deets**
   → **Deploy Schema Changes…** → to Production.
5. **Give yourself the role.** Open Tester answers in a TestFlight build; until this step it shows your
   iCloud account's ID. In CloudKit Console, switch to **Production**, open the **Public** database's
   **Users** records, find that ID, and add the `DeetsDeveloper` role to it.

The CloudKit Console's labels may differ slightly from these.
