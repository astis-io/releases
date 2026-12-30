# Verifying ASTIS release artifacts

Every artifact ships with a SHA-256 checksum (`<asset>.sha256`) and a detached
PGP signature over that SHA-256 digest (`<asset>.asc`). **Always verify before
running** — especially for security tooling.

ASTIS signs its own releases with the same signing API customers use
(`POST /v1/sign`): the signing service receives only the SHA-256 digest of each file,
never the file.

## 1. Checksum

Each asset ships a `<asset>.sha256` next to it:

```sh
echo "$(cat astis-cli-0.8.0-darwin-arm64.tar.gz.sha256)  astis-cli-0.8.0-darwin-arm64.tar.gz" | sha256sum -c
```

## 2. Signature (PGP, over the SHA-256 digest)

ASTIS signs the **SHA-256 digest** of each artifact, never the file content. The
signing service (CryptoVault Service) receives only that 32-byte digest. Customers
who sign through the same API send it only digests as well.

A direct consequence: the signature is over the digest, so the **conventional**

```sh
gpg --verify astis-cli-0.8.0-darwin-arm64.tar.gz.asc astis-cli-0.8.0-darwin-arm64.tar.gz   # ❌ BAD
```

does **not** work — `gpg` would hash the whole file, but the signature is over the
32-byte digest. You hash locally and hand `gpg` the digest instead, in a temporary
keyring that holds only the release signing key, and then check that the signature
was made by the pinned fingerprint:

```sh
# 1. A temporary keyring with only the release signing key (pinned in this repo)
K=$(mktemp -d)
curl -fsSL https://raw.githubusercontent.com/astis-io/releases/main/astis-signing.asc -o astis-signing.asc
gpg --homedir "$K" --import astis-signing.asc
gpg --homedir "$K" --with-colons --fingerprint \
  | awk -F: '$1 == "pub" { p = 1; next } $1 == "fpr" && p { print $10; p = 0 }'
#    must print exactly one line: 1F1101A1778EEDFECF22C9A7B4615113F3C05CDB

# 2. Hash the file locally, give gpg only the digest, keep the status lines of gpg
openssl dgst -sha256 -binary astis-cli-0.8.0-darwin-arm64.tar.gz \
  | gpg --homedir "$K" --status-fd 1 --verify astis-cli-0.8.0-darwin-arm64.tar.gz.asc - > status.txt

# 3. Exactly one good signature, nothing bad or unverifiable, made by the pinned key
grep -c '^\[GNUPG:\] GOODSIG ' status.txt
#    must print 1
grep -E '^\[GNUPG:\] (BADSIG|ERRSIG|EXPSIG|EXPKEYSIG|REVKEYSIG|NO_PUBKEY) ' status.txt
#    must print nothing
awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print $NF }' status.txt
#    must print exactly one line: 1F1101A1778EEDFECF22C9A7B4615113F3C05CDB

# 4. Clean up
gpgconf --homedir "$K" --kill all; rm -rf "$K" status.txt
```

On screen gpg also prints `Good signature from "ASTIS Signing Key <signing@astis.io>"`
and a warning that there is no indication that the signature belongs to the owner.
Step 3 is what establishes the signer. `Good signature` alone is not enough: gpg
prints it for a signature by any key in the keyring, and also, with exit status 0,
for a signature by an expired or revoked key; in those two cases the status lines
carry `EXPKEYSIG` or `REVKEYSIG` instead of `GOODSIG`. The last field of the
`VALIDSIG` line is the primary key's fingerprint; its first field is the signing
subkey's.

Or use the helper, which does steps 1–4 for you and prints `OK: …` only if they all
pass:

```sh
./verify.sh dist/astis-cli/v0.8.0/astis-cli-0.8.0-darwin-arm64.tar.gz
```

## 3. Verify over HTTP (no gpg, no account)

No `gpg`? ASTIS hosts an anonymous verifier. You still compute the SHA-256
yourself; the endpoint needs no API key. ASTIS finds the signer's public key from
the signature itself, so you don't even supply a key:

```sh
HASH=$(openssl dgst -sha256 -binary astis-cli-0.8.0-darwin-arm64.tar.gz | base64)

curl -sS https://api.astis.io/public/v1/verify \
  -H 'Content-Type: application/json' \
  --data "$(jq -n --arg h "$HASH" --rawfile s astis-cli-0.8.0-darwin-arm64.tar.gz.asc \
            '{hash_b64:$h, signature_pgp:$s}')"
# → {"valid": true, "signerFingerprint": "…", "keyRevoked": false, "keyExpired": false}
```

`valid` flips to `false` on any altered byte. You can also fetch the release
signing key by fingerprint (anonymous) — e.g. to pin it or feed `gpg`:

```sh
curl -fsSL https://api.astis.io/public/v1/keys/1F1101A1778EEDFECF22C9A7B4615113F3C05CDB
# → { "fingerprint": "1F1101A1…", "armor": "-----BEGIN PGP PUBLIC KEY BLOCK----- …" }
```

> **Trust note.** The keyless call trusts ASTIS to answer *which* key signed.
> For a trust-minimised check that needs no ASTIS at all, use the local `gpg`
> path (§2) with the pinned release signing key. Both check the same math; they
> differ only in where the public key comes from.

## 4. One step (what the installers do)

`install/*.sh` run §1 and §2 automatically and refuse to install on any
mismatch (fail-closed). They also refuse a version below the minimum written into
the installer, an asset that is not named for the version in the manifest, a file
whose SHA-256 differs from the manifest, and (astis-cli, astis-exec) a binary whose
`--version` does not report the manifest version. If you install manually, run
§1 and §2 yourself.

## The release signing key

```
ASTIS Signing Key <signing@astis.io>
primary key     1F11 01A1 778E EDFE CF22  C9A7 B461 5113 F3C0 5CDB
signing subkey  2103 3187 7D33 48FE E236  4DD0 1063 E88B E978 CE54
algorithm       EdDSA (Ed25519) + SHA-256
created         2026-06-24
expires         2031-06-23
```

The private key is held by the ASTIS key service (CryptoVault Service). It is not
on a build machine and not in this repository, which holds only the public key,
`astis-signing.asc`. Releases are signed through the same `POST /v1/sign` API that
customers use, and only the SHA-256 digest of each file is sent. Every signature
carries audit ids (see [Notations](#notations-in-each-signature)), and
`dist/SIGNATURES.json` lists the audit event id of each artifact.

**Expiry and rotation.** The release signing key expires on 2031-06-23. A new
release signing key will be announced in this repository before then, as any change
of key is: a new `astis-signing.asc`, the new fingerprint in `verify.sh`, the
installers and this file, and an entry in `CHANGELOG.md`. `verify.sh` and the
installers accept only the fingerprint pinned in them, so for them a new key takes
effect only through such a change here. Signatures made with this key do not stay
valid after it expires: gpg then reports `EXPKEYSIG` instead of `GOODSIG` for every
signature made with it, earlier releases included, so those checks fail.

## Notations in each signature

Each signature carries at least these four notations in its hashed (signed) area, so they cannot
be removed or changed without breaking the signature:

| notation | value |
|---|---|
| `audit@astis.io` | the audit event id of this signing (a UUID); `dist/SIGNATURES.json` lists the same value as `audit_event_id` |
| `astis_audit_id@astis.io` | an audit id for this signing in the form `aud_<32 hex digits>` |
| `signer_fingerprint@astis.io` | the primary key fingerprint, as stated by the signer |
| `signer_key_url@astis.io` | `https://api.astis.io/public/v1/keys/<fingerprint>`, where the key can be fetched |

```sh
gpg --list-packets astis-cli-0.8.0-darwin-arm64.tar.gz.asc | grep notation
```

The notations are information, not a check: whoever makes a signature writes them,
so `signer_fingerprint@astis.io` says nothing on its own. The signer is established
by the `VALIDSIG` check in §2.

`dist/SIGNATURES.json` lists every artifact with its SHA-256 and audit event id,
together with the signer's fingerprints. It is signed like the artifacts:
`./verify.sh dist/SIGNATURES.json`.
