#!/usr/bin/env python3
"""Signing for CI through the App Store Connect API, so no Mac or registered device is needed.

  setup    make sure both bundle IDs exist with their capabilities, make a short-lived Apple Distribution
           certificate (private key stays in this runner's keychain), and Mac App Store profiles for both.
  cleanup  delete the profiles and revoke the certificate made by setup.

Reads ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH from the environment. Writes state to build/signing.json.
"""
import base64, json, os, subprocess, sys, time, urllib.request, urllib.error, uuid, pathlib
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, utils

API = "https://api.appstoreconnect.apple.com/v1"
STATE = pathlib.Path("build/signing.json")
BUNDLES = {
    "com.wiztek.hustleblocker": ("Hustle Blocker", ["NETWORK_EXTENSIONS", "APP_GROUPS", "SYSTEM_EXTENSION_INSTALL"]),
    "com.wiztek.hustleblocker.filter": ("Hustle Blocker Filter", ["NETWORK_EXTENSIONS", "APP_GROUPS"]),
}


def b64u(b): return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def token():
    key = serialization.load_pem_private_key(open(os.environ["ASC_KEY_PATH"], "rb").read(), None)
    head = b64u(json.dumps({"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}).encode())
    now = int(time.time())
    body = b64u(json.dumps({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}).encode())
    der = key.sign(f"{head}.{body}".encode(), ec.ECDSA(hashes.SHA256()))
    r, s = utils.decode_dss_signature(der)
    return f"{head}.{body}.{b64u(r.to_bytes(32, 'big') + s.to_bytes(32, 'big'))}"


TOKEN = None


def call(method, path, body=None, ok=(200, 201, 204)):
    global TOKEN
    TOKEN = TOKEN or token()
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            t = r.read()
            return r.status, (json.loads(t) if t else {})
    except urllib.error.HTTPError as e:
        t = e.read().decode()
        if e.code not in ok:
            print(f"{method} {path} -> {e.code}: {t[:600]}")
        return e.code, (json.loads(t) if t.startswith("{") else {})


def ensure_bundle(identifier, name, caps):
    st, r = call("GET", f"/bundleIds?filter[identifier]={identifier}&include=bundleIdCapabilities&limit=20")
    match = [d for d in r.get("data", []) if d["attributes"]["identifier"] == identifier]
    if match:
        bid = match[0]["id"]
        have = {c["attributes"]["capabilityType"] for c in r.get("included", []) if c["type"] == "bundleIdCapabilities"}
    else:
        st, r = call("POST", "/bundleIds", {"data": {"type": "bundleIds", "attributes": {
            "identifier": identifier, "name": name, "platform": "MAC_OS"}}})
        if st != 201: sys.exit(f"couldn't create bundle id {identifier}")
        bid, have = r["data"]["id"], set()
        print("created bundle id", identifier)
    for c in caps:
        if c in have: continue
        st, _ = call("POST", "/bundleIdCapabilities", {"data": {"type": "bundleIdCapabilities",
                     "attributes": {"capabilityType": c},
                     "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}}}}, ok=(201, 409))
        print(f"capability {c} on {identifier}: {st}")
    return bid


def keychain_import(p12, phrase):
    kc = os.path.expanduser("~/Library/Keychains/hb-signing.keychain-db")
    kc_phrase = uuid.uuid4().hex
    run = lambda *a: subprocess.run(a, check=True)
    subprocess.run(["security", "delete-keychain", kc], capture_output=True)
    run("security", "create-keychain", "-p", kc_phrase, kc)
    run("security", "set-keychain-settings", "-lut", "21600", kc)
    run("security", "unlock-keychain", "-p", kc_phrase, kc)
    run("security", "import", p12, "-k", kc, "-P", phrase, "-T", "/usr/bin/codesign", "-T", "/usr/bin/security")
    run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", kc_phrase, kc)
    cur = subprocess.run(["security", "list-keychains", "-d", "user"], capture_output=True, text=True).stdout.split()
    run("security", "list-keychains", "-d", "user", "-s", kc, *[c.strip('"') for c in cur])
    return kc


def setup():
    from cryptography import x509
    from cryptography.x509.oid import NameOID
    from cryptography.hazmat.primitives.serialization import pkcs12
    pathlib.Path("build").mkdir(exist_ok=True)
    ids = {i: ensure_bundle(i, *v) for i, v in BUNDLES.items()}

    from cryptography.hazmat.primitives.asymmetric import rsa
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    csr = x509.CertificateSigningRequestBuilder().subject_name(x509.Name([
        x509.NameAttribute(NameOID.COMMON_NAME, "Hustle Blocker CI"),
        x509.NameAttribute(NameOID.EMAIL_ADDRESS, "ci@hustleblocker.local")])).sign(key, hashes.SHA256())
    csr_pem = csr.public_bytes(serialization.Encoding.PEM).decode()
    st, r = call("POST", "/certificates", {"data": {"type": "certificates", "attributes": {
        "certificateType": "DISTRIBUTION", "csrContent": csr_pem}}})
    if st != 201: sys.exit("couldn't create a distribution certificate (the team may be at its limit)")
    cert_id = r["data"]["id"]
    STATE.write_text(json.dumps({"cert": cert_id, "profiles": []}))
    cert = x509.load_der_x509_certificate(base64.b64decode(r["data"]["attributes"]["certificateContent"]))
    p12_phrase = uuid.uuid4().hex  # made fresh each run, used once, never stored
    # macOS `security import` can't read modern PKCS12 (AES + SHA-256 MAC): use the legacy 3DES/SHA-1 form.
    enc = (serialization.PrivateFormat.PKCS12.encryption_builder().kdf_rounds(2048)
           .key_cert_algorithm(pkcs12.PBES.PBESv1SHA1And3KeyTripleDESCBC).hmac_hash(hashes.SHA1()).build(p12_phrase.encode()))
    p12 = pkcs12.serialize_key_and_certificates(b"hb", key, cert, None, enc)
    pathlib.Path("build/dist.p12").write_bytes(p12)
    keychain_import("build/dist.p12", p12_phrase)
    os.remove("build/dist.p12")
    print("certificate", cert_id, cert.subject.rfc4514_string())

    names, profiles = {}, []
    for ident, bid in ids.items():
        name = f"HB CI {ident} {int(time.time())}"
        st, r = call("POST", "/profiles", {"data": {"type": "profiles", "attributes": {"name": name, "profileType": "MAC_APP_STORE"},
                     "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}},
                                       "certificates": {"data": [{"type": "certificates", "id": cert_id}]}}}})
        if st != 201: sys.exit(f"couldn't create profile for {ident}")
        profiles.append(r["data"]["id"])
        STATE.write_text(json.dumps({"cert": cert_id, "profiles": profiles}))
        a = r["data"]["attributes"]
        content = base64.b64decode(a["profileContent"])
        for d in ["~/Library/MobileDevice/Provisioning Profiles", "~/Library/Developer/Xcode/UserData/Provisioning Profiles"]:
            p = pathlib.Path(os.path.expanduser(d)); p.mkdir(parents=True, exist_ok=True)
            (p / f"{a['uuid']}.provisionprofile").write_bytes(content)
        names[ident] = name
        print("profile", ident, a["uuid"])
    env = os.environ.get("GITHUB_ENV")
    if env:
        with open(env, "a") as f:
            f.write(f"HB_APP_PROFILE={names['com.wiztek.hustleblocker']}\n")
            f.write(f"HB_FILTER_PROFILE={names['com.wiztek.hustleblocker.filter']}\n")


def cleanup():
    if not STATE.exists(): return
    s = json.loads(STATE.read_text())
    for p in s.get("profiles", []):
        print("delete profile", p, call("DELETE", f"/profiles/{p}")[0])
    if s.get("cert"):
        print("revoke cert", s["cert"], call("DELETE", f"/certificates/{s['cert']}")[0])
    subprocess.run(["security", "delete-keychain", os.path.expanduser("~/Library/Keychains/hb-signing.keychain-db")], capture_output=True)


if __name__ == "__main__":
    {"setup": setup, "cleanup": cleanup}[sys.argv[1]]()
