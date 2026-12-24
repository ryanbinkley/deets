"""JoshDeets' App Store text in one place: the listing, review notes and the answers to App Store
Connect's questions. scripts/appstore_listing.py sends the listing to App Store Connect;
`python3 scripts/app_store_text.py` checks Apple's length limits and rewrites docs/APP_STORE.md.
"""
import os, sys
HOST = "https://deets-share.ryanbinkley.workers.dev"
DESCRIPTION = """JoshDeets keeps what you're working on in one place: drinks, meditation, sleep, activity and weight. Each one gets a plan you set and a year of dots that shows at a glance how it's going.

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

JoshDeets isn't medical advice. If you're worried about your drinking or your health, talk to a doctor."""

REVIEW_NOTES = """JoshDeets needs no account or sign-in.

Drinks works straight away. The first launch asks a few questions and suggests a plan; after that, Today (at the top of Drinks) logs a drink.

Meditate, Sleep, Activity and Weight read from Apple Health, read-only; JoshDeets never writes to Health. On a device without Health data these sections explain what to set up. Health data stays on the device and is never stored in iCloud. It leaves the device only if the user shares it with someone they invite (below).

Connecting Oura (Settings > Oura) is optional and needs an Oura account. Everything else works without it.

Sharing: Settings > Sharing > Invite someone makes an invite link. Each person's copy is encrypted on the device with a key that travels in the link, and our server stores only the encrypted copy. To see what the invited person sees, open the link on a second iPhone with JoshDeets, or on the same iPhone: either opens a read-only view of the shared stats.

Check-in reminders (Settings > Check-in) are local notifications."""

# The App Store screenshots, in order: (file in the ci-screenshots branch's app-store/ folder, caption).
SCREENSHOTS = [("00-opens-on-history", "Drinks: the year in dots"), ("01-today", "Drinks: Today"),
               ("07-trends", "Drinks: Trends"), ("20-plan-adjust", "The plan maker"), ("50-sleep-nights", "Sleep"),
               ("56-activity-days", "Activity"), ("62-weight-weigh-ins", "Weight"), ("40-meditation", "Meditate"),
               ("73-following-drinks", "Sharing: what a partner sees")]
CATEGORY, SECONDARY_CATEGORY = "HEALTH_AND_FITNESS", "LIFESTYLE"

FIELDS = [  # (label, value, limit or None, note)
    ("App name", "JoshDeets", 30, "Set in App Information. It must not already be taken."),
    ("Subtitle", "Track drinks, sleep and more", 30, "Shown under the name, and searched."),
    ("Promotional text", "Drink less, sleep better and keep moving, each against a plan you set. See your whole year in dots, and share it with someone who keeps you on track.", 170, "Can be changed any time without a new build."),
    ("Description", DESCRIPTION, 4000, None),
    ("Keywords", "alcohol,drinking,sober,dry,habit,meditation,mindful,steps,workout,weight,oura,accountability,goals", 100, "Commas, no spaces. Words already in the name and subtitle are searched anyway, so they're left out."),
    ("Support URL", HOST + "/support", None, None),
    ("Marketing URL", HOST + "/", None, "Optional."),
    ("Privacy Policy URL", HOST + "/privacy", None, "Under App Privacy."),
    ("Review notes", REVIEW_NOTES, 4000, "App Review Information > Notes. Sign-in required: No."),
]

CHOICES = [  # (where, answer, why)
    ("Category", "Primary: Health & Fitness. Secondary: Lifestyle.", None),
    ("Price", "Free (Pricing and Availability).", "Unless you want to charge."),
    ("Copyright", "2026 followed by your name, or your company's once you have one.", None),
    ("Content rights", "No, it doesn't contain, show or access third-party content.", None),
    ("Encryption (export compliance)", "Already answered by the app: it uses only the encryption built into iOS (HTTPS, and Apple's CryptoKit to seal shared copies), so App Store Connect won't ask.", None),
]

AGE = [
    ("Alcohol, tobacco or drug use or references", "Frequent", "Tracking drinks is the heart of the app."),
    ("Medical or treatment information", "Infrequent", "Standard drinks, and \"talk to a doctor\" notes."),
    ("Health or wellness topics", "Yes", None),
    ("Violence, sexual content, nudity, profanity, horror, mature themes", "None", None),
    ("Gambling, simulated gambling, contests", "None / No", None),
    ("Unrestricted web access", "No", "Links open in Safari."),
    ("User-generated content, messaging or chat", "No", "Sharing is a private read-only copy for people the user invites."),
    ("Advertising", "No", None),
]

PRIVACY = [
    ("Do you or your third-party partners collect data from this app?", "No. App Store will show \"Data Not Collected\".", None),
]
PRIVACY_WHY = [
    "What you log syncs only through the user's own private iCloud database, which the developer can't read.",
    "Apple Health data stays on the iPhone. Shared copies are encrypted on the device with a key only the invited person has; the sharing server stores them but can't open them, and keeps no logs.",
    "The Oura sign-in helper only trades a sign-in code for access, in real time, and stores nothing. Sleep data goes straight from Oura to the iPhone.",
    "No analytics, ads or crash reporting are built in. Tester answers are sent only by TestFlight builds; the App Store build leaves that out.",
]

FIELD = {label: value for label, value, _, _ in FIELDS}


def too_long() -> list[str]:
    return [f"{l}: {len(v)} > {lim}" for l, v, lim, _ in FIELDS if lim and len(v) > lim]

def md():
    out = ["# JoshDeets on the App Store", "",
           "Paste-ready text for App Store Connect, within its limits. Kept with the code so it changes with the app.", ""]
    out += ["## Listing", ""]
    for l, v, lim, note in FIELDS:
        count = f" ({len(v)}/{lim})" if lim else ""
        out += [f"### {l}{count}", ""]
        if note: out += [f"*{note}*", ""]
        out += ["```", v, "```", ""]
    out += ["## Other answers", ""] + [f"- **{w}:** {a}" + (f" {n}" if n else "") for w, a, n in CHOICES] + [""]
    out += ["## Age rating", ""] + [f"- **{q}:** {a}" + (f" ({n})" if n else "") for q, a, n in AGE]
    out += ["", "Apple sets the rating from these answers; expect its adult rating.", ""]
    out += ["## App Privacy", ""] + [f"- **{q}** {a}" for q, a, _ in PRIVACY] + ["", "Why:", ""] + [f"- {w}" for w in PRIVACY_WHY]
    out += ["", "## Screenshots", "",
            "6.9-inch iPhone, 1320 × 2868, from the App Store build's UI test (ci-screenshots branch, app-store/), in this order:", ""]
    out += [f"{i}. {caption} ({name})" for i, (name, caption) in enumerate(SCREENSHOTS, 1)]
    out += ["", "App Store Connect scales these down for smaller iPhones, so no other sizes are needed.", "",
            "## Sending it to App Store Connect", "",
            "Actions › App Store listing › Run workflow, with the build number of an App Store build. It fills in",
            "everything above that App Store Connect takes through its API, adds the screenshots and picks the build.",
            "It never submits, and leaves the age rating, content rights, App Privacy and review contact to you."]
    return "\n".join(out) + "\n"


if __name__ == "__main__":
    if too_long():
        sys.exit("Too long: " + "; ".join(too_long()))
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "APP_STORE.md")
    open(out, "w").write(md())
    for l, v, lim, _ in FIELDS:
        print(f"{l:20} {len(v):5}" + (f" / {lim}" if lim else ""))
