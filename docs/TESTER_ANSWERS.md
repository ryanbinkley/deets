# Tester answers

While Deets is in testing, testers can choose to share their first launch: their answers, how
Deets read them (and whether Apple Intelligence or the built-in reader did it), what they corrected,
and the plan suggested next to the plan they started. It's for tuning how Deets reads people.

- **Testing builds only.** CI builds TestFlight uploads with `DEETS_TESTING=YES`
  (`.github/workflows/ci.yml`). When Deets goes to the App Store, set it to `NO`: the question,
  the note on the reading screen and the Settings switch all disappear, and nothing is sent.
- **Asked once, before the questions,** with "Share my answers" or "Keep them on my phone".
  Testers can change it in Settings → Testing.
- **Not linked to a name.** Each phone gets a random tester ID.
- **Stored in the app's public iCloud database** (record type `OnboardingLog`). Testers can only
  read their own; the developer's iCloud account reads all of them.
- **Waits on the phone** until it's sent, so nothing is lost before the setup below is done.

## Reading them

In a TestFlight build, open Settings and press and hold the word **Settings** for a second and a half.
**Tester answers** lists every shared first launch, newest first. Tap one to see each answer with
Deets' reading under it. **Export** saves them all as a JSON file to send to Claude for tuning.

## One-time iCloud setup (CloudKit Console, works in Safari on an iPad)

Sign in at **icloud.developer.apple.com**, open **CloudKit Database**, pick the container
**iCloud.Com.ryanbinkley.deets**, and choose the **Development** environment.

1. **Record type.** Schema → Record Types → **+** → `OnboardingLog`, with these fields:
   `createdAt` (Date/Time), `build` (String), `tester` (String), `payload` (String). Save.
2. **Indexes.** Schema → Indexes → `OnboardingLog`: add `recordName` (Queryable),
   `createdAt` (Queryable and Sortable) and `tester` (Queryable).
3. **Who can read.** Schema → Security Roles:
   - In the built-in roles, for `OnboardingLog`: **World**: nothing; **Authenticated**: Create;
     **Creator**: Read and Write.
   - **+** a new role named `DeetsDeveloper` with **Read** on `OnboardingLog`.
4. **Deploy.** Deploy Schema Changes… → to **Production** (TestFlight uses Production).
5. **Give yourself the role.** Open Tester answers in a TestFlight build. Until this step it shows
   your iCloud account's ID. In the CloudKit Console's **Production** environment, open the
   **Users** records in the **Public** database, find that ID, and add the `DeetsDeveloper` role to it.

The exact labels in the CloudKit Console may differ slightly. `CloudKit/schema.ckdb` describes the
same record type and role, and the CloudKit schema workflow can load it into Development instead of
steps 1–3 (it needs a CloudKit management token; see `CloudKit/README.md`).
