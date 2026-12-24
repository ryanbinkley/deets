"""App Store Connect API calls with the CI key (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 from the
environment; never printed). The same helper as DadBod's scripts/testflight_status.py.
"""
import json, os, re, time, urllib.error, urllib.parse, urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com/v1/"


def token() -> str:
    raw = os.environ["ASC_KEY_P8"]
    kid = re.sub(r"\s", "", os.environ["ASC_KEY_ID"])
    iss = re.sub(r"\s", "", os.environ["ASC_ISSUER_ID"])
    for value in (kid, iss):
        print(f"::add-mask::{value}")
    body = re.sub(r"-----(BEGIN|END)[A-Z ]*-----", "", raw)
    body = re.sub(r"[^A-Za-z0-9+/=]", "", body)
    pem = "-----BEGIN PRIVATE KEY-----\n" + "\n".join(body[i:i + 64] for i in range(0, len(body), 64)) + "\n-----END PRIVATE KEY-----\n"
    now = int(time.time())
    return jwt.encode({"iss": iss, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
                      pem, algorithm="ES256", headers={"kid": kid, "typ": "JWT"})


TOKEN = token()


def call(method: str, path: str, params: dict | None = None, body: dict | None = None) -> dict:
    """The log is public, so a refusal prints only Apple's error codes and titles, never the details."""
    url = (path if path.startswith("https://") else API + path) + ("?" + urllib.parse.urlencode(params) if params else "")
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Authorization": f"Bearer {TOKEN}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            text = r.read()
            return json.loads(text) if text else {}
    except urllib.error.HTTPError as e:
        try:
            errors = json.loads(e.read().decode(errors="replace")).get("errors", [])
            detail = "; ".join(f"{x.get('code', '?')} ({x.get('title', '')})" for x in errors)
        except ValueError:
            detail = ""
        print(f"::error::{method} {path.split('?')[0]} answered HTTP {e.code}: {detail[:600]}")
        raise


def get(path: str, **params) -> dict:
    return call("GET", path, params)


def patch(kind: str, id_: str, attributes: dict | None = None, relationships: dict | None = None) -> dict:
    data: dict = {"type": kind, "id": id_}
    if attributes:
        data["attributes"] = attributes
    if relationships:
        data["relationships"] = relationships
    return call("PATCH", f"{kind}/{id_}", body={"data": data})
