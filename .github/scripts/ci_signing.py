#!/usr/bin/env python3
"""Registers the app's bundle IDs and makes fresh App Store provisioning profiles
through the App Store Connect API, then installs them for xcodebuild.

Usage: ci_signing.py <dist-cert-serial-hex> <bundle-id>=<env-var>[:CAP,...] [...]

Needs ASC_KEY_ID, ASC_ISSUER_ID, ASC_API_KEY_P8 in the environment (an API key with
the Admin or App Manager role). Writes <env-var>=<profile name> and
<env-var>_UUID=<uuid> to $GITHUB_ENV for each bundle ID.
"""
import base64, json, os, plistlib, subprocess, sys, time, urllib.error, urllib.request

import jwt  # PyJWT[crypto]

API = "https://api.appstoreconnect.apple.com/v1"


def token():
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
        os.environ["ASC_API_KEY_P8"],
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
    )


def call(method, path, body=None):
    url = path if path.startswith("http") else API + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", "Bearer " + token())
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")
        print(f"::error::{method} {path} -> HTTP {e.code}: {detail}")
        if e.code in (401, 403):
            print("::error::The App Store Connect API key needs the Admin or App Manager role "
                  "to register bundle IDs and create profiles.")
        sys.exit(1)


def norm_serial(s):
    return s.replace(":", "").upper().lstrip("0")


def find_certificate(serial):
    want = norm_serial(serial)
    certs = call("GET", "/certificates?limit=200")["data"]
    for c in certs:
        if norm_serial(c["attributes"].get("serialNumber", "")) == want:
            return c["id"]
    seen = ", ".join(f'{c["attributes"]["certificateType"]}:{c["attributes"].get("serialNumber")}' for c in certs)
    print(f"::error::Distribution certificate with serial {serial} not found in the account. Found: {seen}")
    sys.exit(1)


def ensure_bundle_id(identifier, name):
    res = call("GET", f"/bundleIds?filter[identifier]={identifier}&limit=50")["data"]
    for b in res:
        if b["attributes"]["identifier"] == identifier:
            return b["id"]
    print(f"Registering bundle ID {identifier}")
    body = {"data": {"type": "bundleIds",
                     "attributes": {"identifier": identifier, "name": name, "platform": "IOS"}}}
    return call("POST", "/bundleIds", body)["data"]["id"]


def ensure_capabilities(bundle_pk, caps):
    if not caps:
        return
    have = {c["attributes"]["capabilityType"]
            for c in call("GET", f"/bundleIds/{bundle_pk}/bundleIdCapabilities")["data"]}
    for cap in caps:
        if cap in have:
            continue
        print(f"Enabling capability {cap}")
        call("POST", "/bundleIdCapabilities", {"data": {
            "type": "bundleIdCapabilities",
            "attributes": {"capabilityType": cap},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle_pk}}},
        }})


def fresh_profile(name, bundle_pk, cert_id):
    for p in call("GET", f"/profiles?filter[name]={urllib.request.quote(name)}&limit=50")["data"]:
        if p["attributes"]["name"] == name:
            call("DELETE", f"/profiles/{p['id']}")
    body = {"data": {
        "type": "profiles",
        "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundle_pk}},
            "certificates": {"data": [{"type": "certificates", "id": cert_id}]},
        },
    }}
    return base64.b64decode(call("POST", "/profiles", body)["data"]["attributes"]["profileContent"])


def main():
    serial = sys.argv[1]
    pairs = [a.split("=", 1) for a in sys.argv[2:]]
    cert_id = find_certificate(serial)
    dirs = [os.path.expanduser("~/Library/MobileDevice/Provisioning Profiles"),
            os.path.expanduser("~/Library/Developer/Xcode/UserData/Provisioning Profiles")]
    for d in dirs:
        os.makedirs(d, exist_ok=True)
    env_lines = []
    for identifier, var in pairs:
        # <bundle-id>=<env-var>[:CAP1,CAP2] enables those capabilities on the bundle ID first.
        var, _, caps = var.partition(":")
        pk = ensure_bundle_id(identifier, "StageDope " + identifier.rsplit(".", 1)[-1])
        ensure_capabilities(pk, [c for c in caps.split(",") if c])
        name = f"StageDope CI {identifier}"
        content = fresh_profile(name, pk, cert_id)
        plist = plistlib.loads(subprocess.run(["security", "cms", "-D"], input=content,
                                              capture_output=True, check=True).stdout)
        uuid = plist["UUID"]
        for d in dirs:
            with open(os.path.join(d, uuid + ".mobileprovision"), "wb") as f:
                f.write(content)
        print(f"Profile '{name}' uuid={uuid} expires={plist['ExpirationDate']}")
        env_lines += [f"{var}={name}", f"{var}_UUID={uuid}"]
    with open(os.environ["GITHUB_ENV"], "a") as f:
        f.write("\n".join(env_lines) + "\n")


if __name__ == "__main__":
    main()
