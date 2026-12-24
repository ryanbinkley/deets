"""Fills in JoshDeets' App Store version in App Store Connect so it's ready to submit: the name,
subtitle, description, keywords, promotional text, links, category, review notes, screenshots (from
the ci-screenshots branch) and the build to submit. All the text comes from scripts/app_store_text.py.

It never submits, and leaves what only the person should answer: the age rating, content rights,
App Privacy, the review contact (name, phone and email) and, unless COPYRIGHT is given, the copyright.

Reads ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, BUNDLE_ID, BUILD (the build number to submit, which must
be an App Store build), SHOTS (the app-store screenshots folder) and optionally COPYRIGHT from the
environment. The log is public: it prints only states, counts and Apple's error codes.
"""
import hashlib, os, struct, sys, urllib.error, urllib.request

from asc import call, get, patch
import app_store_text as text

SHOTS = os.environ.get("SHOTS", "")
BUILD = os.environ.get("BUILD", "").strip()
COPYRIGHT = os.environ.get("COPYRIGHT", "").strip()
VERSION = "1.0"
# App Store screenshot sizes (portrait) and the display slot each goes in.
SIZES = {(1320, 2868): "APP_IPHONE_67", (1290, 2796): "APP_IPHONE_67", (1260, 2736): "APP_IPHONE_67",
         (1284, 2778): "APP_IPHONE_65", (1242, 2688): "APP_IPHONE_65"}
EDITABLE = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED")

DONE: list[str] = []
PROBLEMS: list[str] = []


def step(name: str, fn) -> None:
    """Runs one part; if App Store Connect refuses it, says so and goes on with the rest."""
    try:
        fn()
        DONE.append(name)
    except urllib.error.HTTPError as e:
        PROBLEMS.append(name)
        print(f"::warning::{name}: App Store Connect answered HTTP {e.code} (see the error above).")
    except SystemExit as e:
        PROBLEMS.append(name)
        print(e.code)


def png_size(path: str) -> tuple[int, int]:
    with open(path, "rb") as f:
        head = f.read(24)
    return struct.unpack(">II", head[16:24])


def upload_screenshots(loc_id: str) -> None:
    files = [os.path.join(SHOTS, f"{n}.png") for n, _ in text.SCREENSHOTS]
    missing = [os.path.basename(f) for f in files if not os.path.exists(f)]
    if missing:
        raise SystemExit(f"::error::Screenshots missing from {SHOTS or '(not set)'}: {', '.join(missing)}")
    sizes = {png_size(f) for f in files}
    if len(sizes) != 1 or next(iter(sizes)) not in SIZES:
        raise SystemExit(f"::error::The screenshots are {sorted(sizes)}, not one size the App Store takes.")
    size = next(iter(sizes))
    slot = SIZES[size]

    sets = get(f"appStoreVersionLocalizations/{loc_id}/appScreenshotSets", limit="50")["data"]
    shot_set = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == slot), None)
    if shot_set is None:
        shot_set = call("POST", "appScreenshotSets", body={"data": {
            "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": slot},
            "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc_id}}}}})["data"]
    old = get(f"appScreenshotSets/{shot_set['id']}/appScreenshots", limit="50")["data"]
    for o in old:
        call("DELETE", f"appScreenshots/{o['id']}")

    for i, path in enumerate(files, 1):
        raw = open(path, "rb").read()
        shot = call("POST", "appScreenshots", body={"data": {
            "type": "appScreenshots", "attributes": {"fileName": f"{i:02d}-{os.path.basename(path)}", "fileSize": len(raw)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": shot_set["id"]}}}}})["data"]
        for op in shot["attributes"]["uploadOperations"]:
            chunk = raw[op["offset"]:op["offset"] + op["length"]]
            req = urllib.request.Request(op["url"], data=chunk, method=op["method"],
                                         headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])})
            with urllib.request.urlopen(req, timeout=60):
                pass
        patch("appScreenshots", shot["id"], {"uploaded": True, "sourceFileChecksum": hashlib.md5(raw).hexdigest()})
    print(f"Screenshots: replaced {len(old)} with {len(files)} in the 6.9-inch slot ({slot}, {size[0]}x{size[1]}), in order.")


def main() -> None:
    if text.too_long():
        sys.exit("::error::Too long for App Store Connect: " + "; ".join(text.too_long()))
    if not BUILD.isdigit():
        sys.exit("::error::Say which build to submit (the build number of an App Store build, e.g. 276).")
    bundle = os.environ["BUNDLE_ID"].strip()
    apps = get("apps", **{"filter[bundleId]": bundle, "fields[apps]": "name,primaryLocale,bundleId"})["data"]
    apps = [a for a in apps if a["attributes"]["bundleId"] == bundle] or apps
    if not apps:
        sys.exit(f"::error::No app with bundle ID {bundle}.")
    app = apps[0]
    locale = app["attributes"]["primaryLocale"]
    print(f"App: {app['attributes']['name']}, Apple ID {app['id']}, language {locale}")

    # The version being prepared (a new app starts with 1.0 waiting to be filled in).
    versions = get(f"apps/{app['id']}/appStoreVersions", limit="10", **{"filter[platform]": "IOS",
                   "fields[appStoreVersions]": "versionString,appStoreState,releaseType,copyright"})["data"]
    editable = [v for v in versions if v["attributes"]["appStoreState"] in EDITABLE]
    if not editable:
        if versions:
            sys.exit(f"::error::No version open for editing (versions: {[v['attributes']['appStoreState'] for v in versions]}).")
        editable = [call("POST", "appStoreVersions", body={"data": {
            "type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": VERSION},
            "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}}}})["data"]]
        print(f"Version {VERSION}: made")
    version = editable[0]
    vid = version["id"]
    va = version["attributes"]
    print(f"Version {va['versionString']}: {va['appStoreState']}, release {va.get('releaseType')}")

    if COPYRIGHT:
        step("Copyright", lambda: (patch("appStoreVersions", vid, {"copyright": COPYRIGHT}), print("Copyright: set")))

    # Name, subtitle, privacy link and category (on the app's info being prepared).
    def app_info() -> None:
        infos = get(f"apps/{app['id']}/appInfos", limit="10")["data"]
        info = next((i for i in infos if i["attributes"].get("state", i["attributes"].get("appStoreState"))
                     not in ("READY_FOR_DISTRIBUTION", "READY_FOR_SALE")), infos[0])
        patch("appInfos", info["id"], relationships={
            "primaryCategory": {"data": {"type": "appCategories", "id": text.CATEGORY}},
            "secondaryCategory": {"data": {"type": "appCategories", "id": text.SECONDARY_CATEGORY}}})
        print("Category: Health & Fitness, then Lifestyle")
        info_locs = get(f"appInfos/{info['id']}/appInfoLocalizations", limit="50")["data"]
        info_loc = next((l for l in info_locs if l["attributes"]["locale"] == locale), None)
        attrs = {"subtitle": text.FIELD["Subtitle"], "privacyPolicyUrl": text.FIELD["Privacy Policy URL"]}
        if not info_loc:
            raise SystemExit("::error::No app info in the app's language.")
        patch("appInfoLocalizations", info_loc["id"], attrs)
        print("Subtitle and privacy policy link: set")
        if info_loc["attributes"].get("name") != text.FIELD["App name"]:
            patch("appInfoLocalizations", info_loc["id"], {"name": text.FIELD["App name"]})
        print(f"Name: {text.FIELD['App name']}")
    step("Name, subtitle, privacy link and category", app_info)

    # Description, keywords, promotional text and links.
    loc = None

    def texts() -> None:
        nonlocal loc
        locs = get(f"appStoreVersions/{vid}/appStoreVersionLocalizations", limit="50")["data"]
        loc = next((l for l in locs if l["attributes"]["locale"] == locale), None)
        attrs = {"description": text.FIELD["Description"], "keywords": text.FIELD["Keywords"],
                 "promotionalText": text.FIELD["Promotional text"], "supportUrl": text.FIELD["Support URL"],
                 "marketingUrl": text.FIELD["Marketing URL"]}
        if loc:
            patch("appStoreVersionLocalizations", loc["id"], attrs)
        else:
            loc = call("POST", "appStoreVersionLocalizations", body={"data": {
                "type": "appStoreVersionLocalizations", "attributes": {"locale": locale, **attrs},
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})["data"]
        print(f"Description ({len(attrs['description'])}), keywords ({len(attrs['keywords'])}), promotional text, "
              "support and marketing links: set")
    step("Description, keywords and links", texts)

    # Notes for Apple's reviewer (the contact details are left for the person to fill in).
    def review_notes() -> None:
        try:
            detail = call("GET", f"appStoreVersions/{vid}/appStoreReviewDetail").get("data")
        except urllib.error.HTTPError as e:
            if e.code != 404:
                raise
            detail = None
        review = {"notes": text.FIELD["Review notes"], "demoAccountRequired": False}
        if detail:
            patch("appStoreReviewDetails", detail["id"], review)
        else:
            call("POST", "appStoreReviewDetails", body={"data": {
                "type": "appStoreReviewDetails", "attributes": review,
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
        print("Review notes: set (sign-in not required)")
    step("Review notes", review_notes)

    if loc:
        step("Screenshots", lambda: upload_screenshots(loc["id"]))

    # The build to submit: the one named, once Apple has processed it.
    def build() -> None:
        found = get("builds", **{"filter[app]": app["id"], "filter[version]": BUILD,
                                 "fields[builds]": "version,processingState,expired,usesNonExemptEncryption"})["data"]
        if not found:
            raise SystemExit(f"::error::App Store Connect has no build {BUILD} for this app.")
        b = found[0]["attributes"]
        if b["processingState"] != "VALID" or b["expired"]:
            raise SystemExit(f"::error::Build {BUILD} isn't ready (processing {b['processingState']}, expired {b['expired']}).")
        call("PATCH", f"appStoreVersions/{vid}/relationships/build", body={"data": {"type": "builds", "id": found[0]["id"]}})
        print(f"Build {BUILD}: chosen for version {va['versionString']} (encryption answer on the build: "
              f"{'none needed' if b.get('usesNonExemptEncryption') is False else b.get('usesNonExemptEncryption')})")
    step("Build", build)

    print(f"Done: {', '.join(DONE) or 'nothing'}.")
    if PROBLEMS:
        print(f"::warning::Not done: {', '.join(PROBLEMS)}.")
    print("Not submitted. Left for you in App Store Connect: age rating, content rights, App Privacy, "
          "the review contact" + ("" if COPYRIGHT else ", copyright") + ", price, then Add for Review and Submit.")
    if PROBLEMS:
        sys.exit(1)


if __name__ == "__main__":
    main()
