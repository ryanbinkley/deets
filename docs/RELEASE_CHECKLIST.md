# Before JoshDeets goes to the App Store

Things decided during testing to come back to at launch. Listing text, App Privacy and age rating
answers are in [APP_STORE.md](APP_STORE.md).

- **Turn off testing.** Done as a build option: Actions › CI › Run workflow, tick "App Store build".
  It builds with `DEETS_TESTING=NO` (no tester answer sharing, reading-screen note, Settings ›
  Testing, plan feedback box or Tester answers screen), takes the 6.9-inch screenshots, and uploads
  to TestFlight; submit that build. Decide whether to delete the testers' `OnboardingLog` records in
  the CloudKit Console.
- **Repository visibility.** Deets was made public on Dec 5, 2026 so its builds were free. Decide
  whether to make it private again (Settings → General → Danger Zone). Private builds count against
  GitHub's monthly allowance, so set up a payment method and an Actions budget first. Copies made while
  it was public can't be recalled.
- **ADN Editions (First-Repo) is public.** If it might be sold, make it private, add an
  "All rights reserved" notice, and limit its Mac builds to `main` or manual runs before it does.
- **Developer name.** Change the App Store seller name from the personal name to a company:
  form a legal entity (an LLC, for example), get its free D-U-N-S number, make sure it has a website,
  then ask Apple Developer Support to convert the membership from individual to organization.
- **Privacy.** Done: the privacy policy, terms and support pages are built from `docs/PRIVACY.md`,
  `TERMS.md` and `SUPPORT.md` and served by the sharing server at /privacy, /terms and /support;
  Settings › About links to them. The support page's contact is `SUPPORT_CONTACT` in
  `server/share/wrangler.toml`. Still to do: fill in App Privacy ("Data Not Collected"; see APP_STORE.md).
- **Listing.** Actions › App Store listing › Run workflow, with the App Store build's number, fills in
  the listing, screenshots, review notes and build (`scripts/appstore_listing.py`, text from
  `scripts/app_store_text.py`). Left by hand: age rating, content rights, App Privacy, the review
  contact, copyright (or the workflow's copyright box), price, then Add for Review and Submit.
- **Apple Health.** Keep health data read from HealthKit out of iCloud (Apple's rule). JoshDeets
  caches it on the phone only, and it leaves the phone only as sealed copies for people the user
  invites. The privacy policy must say
  what's read from Health and that it stays on the phone. In App Privacy, HealthKit data that never
  leaves the device isn't "collected". App Review checks that the HealthKit purpose text matches what
  the app does, and that HealthKit isn't used for advertising.
- **Oura.** The Oura connection stays in the App Store build. Until Oura approves the app, at most 10
  people can connect. To apply: on Oura's developer site (cloud.ouraring.com/oauth/applications),
  open the app, update its name to JoshDeets and its privacy policy and terms links to the /privacy
  and /terms pages, then submit it for review. The privacy policy says that Oura sign-in passes
  through the sign-in helper (`server/oura`) and that sleep data doesn't.
- **iCloud and health information.** App Review guideline 5.1.3 says apps may not store personal
  health information in iCloud. Drinks and plans sync through the user's private iCloud database;
  check whether Apple counts a drink log as health information before launch, and if so, offer sync
  as an opt-in or keep the log on the device.

