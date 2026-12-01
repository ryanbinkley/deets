# Apple setup (from an iPad, no Mac needed)

One-time steps that let GitHub build Deets and send it to TestFlight on your iPhone.
Do them in Safari on the iPad. Allow about 30 minutes, plus Apple's approval wait in step 1.

You'll collect four values along the way, all of which go into GitHub in step 7:

| Secret name     | What it is                                  | From step |
|-----------------|---------------------------------------------|-----------|
| `APPLE_TEAM_ID` | Your 10-character Team ID                   | 2         |
| `ASC_KEY_ID`    | The API key's ID                            | 6         |
| `ASC_ISSUER_ID` | The issuer ID shown above your keys         | 6         |
| `ASC_KEY_P8`    | The full text of the downloaded `.p8` file  | 6         |

---

## 1. Join the Apple Developer Program ($99/year)

1. Install the **Apple Developer** app from the App Store and sign in with your Apple ID.
2. **Account → Enroll today**, choose **Individual**, and pay.
3. Wait for the "Welcome to the Apple Developer Program" email. This usually takes a few hours and occasionally up to two days.

## 2. Find your Team ID

[developer.apple.com/account](https://developer.apple.com/account) → scroll to **Membership details** → copy **Team ID** (10 letters and digits). This is `APPLE_TEAM_ID`.

## 3. Register the app's bundle ID

Deets uses the bundle ID **`Com.ryanbinkley.deets`** (registered with a capital C, because the iPad capitalises the first letter of a field; it must match `Config/Deets.xcconfig` exactly). If you register a different one, tell Claude.

> Tip: on an iPad, check the first letter of every identifier you type. Safari capitalises it automatically.

1. [developer.apple.com/account/resources/identifiers](https://developer.apple.com/account/resources/identifiers/list) → **+**.
2. Choose **App IDs** → **App** → Continue.
3. Description: `Deets`. Bundle ID: **Explicit**, `Com.ryanbinkley.deets`.
4. Under Capabilities, tick **iCloud** (choose *Include CloudKit support*) and **Push Notifications** (CloudKit uses silent pushes to sync).
5. Continue → Register.

## 4. Create the iCloud container

1. Same page, change the filter at the top right from *App IDs* to **iCloud Containers** → **+**.
2. Description: `Deets`. Identifier: **`iCloud.Com.ryanbinkley.deets`** → Continue → Register.
3. Back to **App IDs** → open **Deets** → next to iCloud press **Configure** (or **Edit**) → tick `iCloud.Com.ryanbinkley.deets` → Continue → **Save**.

## 5. Create the app in App Store Connect

1. [appstoreconnect.apple.com](https://appstoreconnect.apple.com) → **Apps** → **+** → **New App**.
2. Platform **iOS**. Name: `Deets` (if it's taken, use something like `Deets Drink Log`; only you will see it in TestFlight).
3. Primary language: English (U.S.). Bundle ID: pick **Com.ryanbinkley.deets**. SKU: `deets`. User access: Full Access.
4. Create. Nothing else on that page needs filling in for TestFlight.

## 6. Create an App Store Connect API key

This key is what lets GitHub's Mac sign and upload builds for you.

1. App Store Connect → **Users and Access** → **Integrations** tab → **App Store Connect API** → **Team Keys**.
   (The first time, you may need to press **Request Access** and accept the terms.)
2. **+** → Name: `GitHub` → Access: **Admin** → Generate.
   Admin is needed because GitHub creates the signing certificate and App Store profile for you.
   (They appear under Certificates and Profiles as an *Apple Distribution* certificate and
   *Deets App Store CI*. Leave them; each build reuses them. No test device is needed.)
3. Copy the **Issuer ID** shown above the list → `ASC_ISSUER_ID`.
4. Copy the new key's **Key ID** → `ASC_KEY_ID`.
5. Press **Download** (you can only download it **once**). It saves `AuthKey_XXXXXXXXXX.p8` to Files → Downloads.
6. To copy its contents on an iPad: in **Files**, long-press the file → **Rename** → change the ending from `.p8` to `.txt` → open it → select all → Copy. That text (from `-----BEGIN PRIVATE KEY-----` to `-----END PRIVATE KEY-----`) is `ASC_KEY_P8`.
7. Keep the file somewhere private, or delete it once step 7 is done; GitHub keeps an encrypted copy.

## 7. Add the four secrets to GitHub

[github.com/ryanbinkley/deets/settings/secrets/actions](https://github.com/ryanbinkley/deets/settings/secrets/actions) → **New repository secret**, once for each:

- `APPLE_TEAM_ID`
- `ASC_KEY_ID`
- `ASC_ISSUER_ID`
- `ASC_KEY_P8` (paste the whole text, including the BEGIN and END lines)

Secrets are encrypted; nobody (including Claude) can read them back.

## 8. Get the build on your iPhone

1. Install **TestFlight** from the App Store on your iPhone.
2. Tell Claude the secrets are in. The next push to `main` (or a manual run of the **CI** workflow with *Upload to TestFlight* ticked) archives the app and uploads it.
3. Apple processes the build for 5–30 minutes. Then in App Store Connect → your app → **TestFlight** → **Internal Testing** → **+** to create a group (e.g. `Me`) → add yourself → choose the build.
4. Open the invite email on the iPhone → **View in TestFlight** → **Install**.

After that, each new build shows up in TestFlight automatically; tap **Update**.

## 9. Bring over your DrinkControl history

1. In DrinkControl, export your data as CSV and save it to Files (or AirDrop it to the phone).
2. In Deets: **Settings** (the slider icon on Today) → **Import from DrinkControl** → pick the file.
3. Importing the same file again is safe; rows already in Deets are skipped.

---

### If something fails

- **"iCloud container"** or **"doesn't include the … entitlement"** errors: re-check steps 3 and 4. The container must be ticked on the App ID, and Push Notifications switched on.
- **"won't issue another distribution certificate"**: Apple allows only a few. Revoke an old *Apple Distribution* certificate you no longer use under Certificates, then run the build again.
- **"Cloud signing permission error"**: the API key in step 6 needs **Admin** access.
- **Build number already used**: just push again; each run uses a new build number.
- Anything else: send Claude the failing run's link or a screenshot of the error.
