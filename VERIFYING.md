# Verifying ASTIS release artifacts

Every artifact ships with a SHA-256 checksum (`<asset>.sha256`) and a detached
PGP signature (`<asset>.asc`). **Always verify before running** — especially for
security tooling.

ASTIS signs its own releases with the **same zero-knowledge signing API customers
use** (`POST /v1/sign`). We eat our own dog food: the signer never sees the file.

## 1. Checksum

Each asset ships a `<asset>.sha256` next to it:

```sh
echo "$(cat astis-cli-0.6.1-darwin-arm64.tar.gz.sha256)  astis-cli-0.6.1-darwin-arm64.tar.gz" | sha256sum -c
```

## 2. Signature (PGP, hash-first / zero-knowledge)

ASTIS signs the **SHA-256 digest** of each artifact — never the file content.
The signer (CryptoVault Service) only ever receives 32 bytes. This is the same
hash-first property every customer gets: the document never crosses the ASTIS edge.

A direct consequence: the signature is over the digest, so the **conventional**

```sh
gpg --verify astis-cli-0.6.1-darwin-arm64.tar.gz.asc astis-cli-0.6.1-darwin-arm64.tar.gz   # ❌ BAD
```

does **not** work — `gpg` would hash the whole file, but the signature is over the
32-byte digest. You hash locally and hand `gpg` the digest instead:

```sh
# one-time: import the signer certificate (pinned in this repo)
curl -fsSL https://raw.githubusercontent.com/astis-io/releases/main/astis-signing.asc -o astis-signing.asc
gpg --import astis-signing.asc

# verify: hash locally, feed the digest to gpg
openssl dgst -sha256 -binary astis-cli-0.6.1-darwin-arm64.tar.gz \
  | gpg --verify astis-cli-0.6.1-darwin-arm64.tar.gz.asc -
```

Or use the helper (does the hash+verify for you):

```sh
./verify.sh dist/astis-cli/v0.6.1/astis-cli-0.6.1-darwin-arm64.tar.gz
```

Expected: `gpg: Good signature from "ASTIS Signing Key <signing@astis.io>"`.

## 3. Verify over HTTP (no gpg, no account)

No `gpg`? ASTIS hosts an anonymous verifier. You still compute the SHA-256
yourself; the endpoint needs no API key. ASTIS resolves the signer certificate
from the signature itself, so you don't even supply a key:

```sh
HASH=$(openssl dgst -sha256 -binary astis-cli-0.6.1-darwin-arm64.tar.gz | base64)

curl -sS https://api.astis.io/public/v1/verify \
  -H 'Content-Type: application/json' \
  --data "$(jq -n --arg h "$HASH" --rawfile s astis-cli-0.6.1-darwin-arm64.tar.gz.asc \
            '{hash_b64:$h, signature_pgp:$s}')"
# → {"valid": true, "signerFingerprint": "…", "keyRevoked": false, "keyExpired": false}
```

`valid` flips to `false` on any altered byte. You can also fetch the certificate
by fingerprint (anonymous) — e.g. to pin it or feed `gpg`:

```sh
curl -fsSL https://api.astis.io/public/v1/keys/1F1101A1778EEDFECF22C9A7B4615113F3C05CDB
# → { "fingerprint": "1F1101A1…", "armor": "-----BEGIN PGP PUBLIC KEY BLOCK----- …" }
```

> **Trust note.** The keyless call trusts ASTIS to answer *which* key signed.
> For a trust-minimised check that needs no ASTIS at all, use the local `gpg`
> path (§2) with the pinned certificate. Both check the same math; they differ
> only in where the public key comes from.

## 4. One step (what the installers do)

`install/*.sh` perform checksum + PGP signature verification automatically and
refuse to install on any mismatch (fail-closed). If you install manually, run
steps 1–2 yourself.

## Signer identity

```
ASTIS Signing Key <signing@astis.io>
fingerprint  1F11 01A1 778E EDFE CF22  C9A7 B461 5113 F3C0 5CDB
algorithm    EdDSA (Ed25519) + SHA-256
```

The private key lives in CVS under a per-org PIN-gated KEK (3-party split: admin
PIN + ASTIS server factor + platform key) — ASTIS cannot use it alone. Rotations
are announced here; old keys stay valid for already-signed releases.

## Built-in transparency

Each signature carries three **signed** notation subpackets (hashed — they cannot
be stripped without breaking the signature):

| notation | meaning |
|---|---|
| `astis_audit_id@astis.io` / `audit@astis.io` | the audit-service event id for this signing |
| `verify_url@astis.io` | public verification URL for this signature |
| `signer_wkd_url@astis.io` | WKD URL to fetch this signer's certificate |

```sh
gpg --list-packets astis-cli-0.6.1-darwin-arm64.tar.gz.asc | grep notation
```

`dist/SIGNATURES.json` lists every artifact with its SHA-256, signer fingerprint,
and audit id.
