# Before Deets goes to the App Store

Things decided during testing to come back to at launch.

- **Turn off testing.** In `.github/workflows/ci.yml`, change `DEETS_TESTING=YES` to `NO` for the
  App Store build. That removes tester answer sharing, the reading-screen note, Settings → Testing,
  the plan feedback box and the Tester answers screen. Decide whether to delete the testers'
  `OnboardingLog` records in the CloudKit Console.
- **Repository visibility.** Deets was made public on Dec 5, 2026 so its builds were free. Decide
  whether to make it private again (Settings → General → Danger Zone). Private builds count against
  GitHub's monthly allowance, so set up a payment method and an Actions budget first. Copies made while
  it was public can't be recalled.
- **ADN Editions (First-Repo) is public.** If it might be sold, make it private, add an
  "All rights reserved" notice, and limit its Mac builds to `main` or manual runs before it does.
- **Developer name.** Change the App Store seller name from the personal name to a company:
  form a legal entity (an LLC, for example), get its free D-U-N-S number, make sure it has a website,
  then ask Apple Developer Support to convert the membership from individual to organization.
- **Privacy.** Deets handles health information: add a privacy policy URL and fill in App Privacy in
  App Store Connect (data stays on the device and in the user's iCloud; nothing is collected once
  testing is off).
- **Apple Health (Meditation).** Keep health data read from HealthKit out of iCloud and off any
  server (Apple's rule; Deets keeps meditation sessions in memory only). The privacy policy must say
  what's read from Health and that it stays on the phone. In App Privacy, HealthKit data that never
  leaves the device isn't "collected". App Review checks that the HealthKit purpose text matches what
  the app does, and that HealthKit isn't used for advertising.
- **Oura.** Apply for Oura's approval of the Deets app (new Oura apps connect 10 people at most).
  Review `docs/PRIVACY.md` and `docs/TERMS.md` (drafts) and host them somewhere permanent. The
  privacy policy must say that Oura sign-in passes through Deets' sign-in helper (`server/oura`) and
  that sleep data doesn't.
- **iCloud and health information.** App Review guideline 5.1.3 says apps may not store personal
  health information in iCloud. Drinks and plans sync through the user's private iCloud database;
  check whether Apple counts a drink log as health information before launch, and if so, offer sync
  as an opt-in or keep the log on the device.

