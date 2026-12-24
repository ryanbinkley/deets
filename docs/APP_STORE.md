# JoshDeets on the App Store

Paste-ready text for App Store Connect, within its limits. Kept with the code so it changes with the app.

## Listing

### App name (9/30)

*Set in App Information. It must not already be taken.*

```
JoshDeets
```

### Subtitle (28/30)

*Shown under the name, and searched.*

```
Track drinks, sleep and more
```

### Promotional text (149/170)

*Can be changed any time without a new build.*

```
Drink less, sleep better and keep moving, each against a plan you set. See your whole year in dots, and share it with someone who keeps you on track.
```

### Description (1853/4000)

```
JoshDeets keeps what you're working on in one place: drinks, meditation, sleep, activity and weight. Each one gets a plan you set and a year of dots that shows at a glance how it's going.

DRINKS
Log a drink in a couple of taps, or let a day with nothing logged count as dry. JoshDeets counts in standard drinks, the World Health Organization's measure, so a pint and a glass of wine compare fairly. Choose a plan that suits you: step down over a few weeks, keep it steady, or set your own rules, like no drinks on weeknights. Today shows where you stand, History shows your year, and Trends shows which way you're heading.

MEDITATE
Sessions from your meditation app, read from Apple Health, as a year of dots on the way to a yearly plan.

SLEEP
Nights from your Apple Watch, Oura ring or sleep app, read from Apple Health and set against weekly plans for sleep score, deep and REM sleep, efficiency or lowest heart rate. Connect Oura to add sleep score, restfulness and HRV.

ACTIVITY
Workouts, steps and heart rate from Apple Health, as active days against weekly plans for strength workouts, steps and hard efforts.

WEIGHT
Weigh-ins and body fat from your scale, through Apple Health, with trend lines toward your plan.

SHARE IT WITH SOMEONE WHO KEEPS YOU ON TRACK
Invite a partner, a friend or a coach to see your stats, read-only. You choose which sections each person sees, and you can stop at any time. Their copy updates on its own when you log or when Apple Health gets something new, and it's sealed so only their iPhone can open it.

PRIVATE BY DESIGN
No account, no ads, no analytics. What you log stays on your iPhone and in your own iCloud. What JoshDeets reads from Apple Health stays on your iPhone and is never copied to iCloud.

JoshDeets isn't medical advice. If you're worried about your drinking or your health, talk to a doctor.
```

### Keywords (98/100)

*Commas, no spaces. Words already in the name and subtitle are searched anyway, so they're left out.*

```
alcohol,drinking,sober,dry,habit,meditation,mindful,steps,workout,weight,oura,accountability,goals
```

### Support URL

```
https://deets-share.ryanbinkley.workers.dev/support
```

### Marketing URL

*Optional.*

```
https://deets-share.ryanbinkley.workers.dev/
```

### Privacy Policy URL

*Under App Privacy.*

```
https://deets-share.ryanbinkley.workers.dev/privacy
```

### Review notes (1037/4000)

*App Review Information > Notes. Sign-in required: No.*

```
JoshDeets needs no account or sign-in.

Drinks works straight away. The first launch asks a few questions and suggests a plan; after that, Today (at the top of Drinks) logs a drink.

Meditate, Sleep, Activity and Weight read from Apple Health, read-only; JoshDeets never writes to Health. On a device without Health data these sections explain what to set up. Health data stays on the device and is never stored in iCloud. It leaves the device only if the user shares it with someone they invite (below).

Connecting Oura (Settings > Oura) is optional and needs an Oura account. Everything else works without it.

Sharing: Settings > Sharing > Invite someone makes an invite link. Each person's copy is encrypted on the device with a key that travels in the link, and our server stores only the encrypted copy. To see what the invited person sees, open the link on a second iPhone with JoshDeets, or on the same iPhone: either opens a read-only view of the shared stats.

Check-in reminders (Settings > Check-in) are local notifications.
```

## Other answers

- **Category:** Primary: Health & Fitness. Secondary: Lifestyle.
- **Price:** Free (Pricing and Availability). Unless you want to charge.
- **Copyright:** 2026 followed by your name, or your company's once you have one.
- **Content rights:** No, it doesn't contain, show or access third-party content.
- **Encryption (export compliance):** Already answered by the app: it uses only the encryption built into iOS (HTTPS, and Apple's CryptoKit to seal shared copies), so App Store Connect won't ask.

## Age rating

- **Alcohol, tobacco or drug use or references:** Frequent (Tracking drinks is the heart of the app.)
- **Medical or treatment information:** Infrequent (Standard drinks, and "talk to a doctor" notes.)
- **Health or wellness topics:** Yes
- **Violence, sexual content, nudity, profanity, horror, mature themes:** None
- **Gambling, simulated gambling, contests:** None / No
- **Unrestricted web access:** No (Links open in Safari.)
- **User-generated content, messaging or chat:** No (Sharing is a private read-only copy for people the user invites.)
- **Advertising:** No

Apple sets the rating from these answers; expect its adult rating.

## App Privacy

- **Do you or your third-party partners collect data from this app?** No. App Store will show "Data Not Collected".

Why:

- What you log syncs only through the user's own private iCloud database, which the developer can't read.
- Apple Health data stays on the iPhone. Shared copies are encrypted on the device with a key only the invited person has; the sharing server stores them but can't open them, and keeps no logs.
- The Oura sign-in helper only trades a sign-in code for access, in real time, and stores nothing. Sleep data goes straight from Oura to the iPhone.
- No analytics, ads or crash reporting are built in. Tester answers are sent only by TestFlight builds; the App Store build leaves that out.

## Screenshots

6.9-inch iPhone, 1320 × 2868, from the App Store build's UI test (ci-screenshots branch, app-store/), in this order:

1. Drinks: the year in dots (00-opens-on-history)
2. Drinks: Today (01-today)
3. Drinks: Trends (07-trends)
4. The plan maker (20-plan-adjust)
5. Sleep (50-sleep-nights)
6. Activity (56-activity-days)
7. Weight (62-weight-weigh-ins)
8. Meditate (40-meditation)
9. Sharing: what a partner sees (73-following-drinks)

App Store Connect scales these down for smaller iPhones, so no other sizes are needed.

## Sending it to App Store Connect

Actions › App Store listing › Run workflow, with the build number of an App Store build. It fills in
everything above that App Store Connect takes through its API, adds the screenshots and picks the build.
It never submits, and leaves the age rating, content rights, App Privacy and review contact to you.
