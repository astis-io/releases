#!/bin/sh
# ASTIS installer — astis-mcpd
# Usage:  curl -fsSL https://raw.githubusercontent.com/astis-io/releases/main/install/astis-mcpd.sh | sh
#
# Detects OS/arch, reads the manifest (version and asset URL; the manifest is not
# signed), downloads the matching asset,
# verifies sha256 + PGP signature, installs to a bin dir. Fail-closed:
# refuses to install if the target isn't published yet, if gpg/openssl are
# missing, if the .asc is absent, or unless the signature is good and made by the
# ASTIS signing key pinned below. Signature verification is MANDATORY.
set -eu

PRODUCT="astis-mcpd"
REPO="astis-io/releases"
# ASTIS_RELEASES_URL changes where the manifest and the key file are read from (for
# example a local copy of this repository, for testing); asset URLs are taken from the
# manifest as written. It does not change which key must have signed: that
# fingerprint is fixed below.
RAW="${ASTIS_RELEASES_URL:-https://raw.githubusercontent.com/${REPO}/main}"
MANIFEST_URL="${RAW}/manifests/${PRODUCT}/latest.json"
PUBKEY_URL="${RAW}/astis-signing.asc"
BIN_DIR="${ASTIS_BIN_DIR:-/usr/local/bin}"

say()  { printf '%s\n' "[$PRODUCT] $*"; }
die()  { printf '%s\n' "[$PRODUCT] ERROR: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing required tool: $1"; }

need curl

# ── detect platform → canonical tokens ──────────────────────────────
os=$(uname -s)
case "$os" in
  Linux)  OS=linux ;;
  Darwin) OS=darwin ;;
  *) die "unsupported OS: $os (this installer covers linux/darwin; Windows: download from the Releases page)";;
esac
arch=$(uname -m)
case "$arch" in
  x86_64|amd64)  ARCH=amd64 ;;
  arm64|aarch64) ARCH=arm64 ;;
  *) die "unsupported arch: $arch";;
esac
say "platform: ${OS}-${ARCH}"

# ── fetch manifest ──────────────────────────────────────────────────
manifest=$(curl -fsSL "$MANIFEST_URL") || die "cannot fetch manifest: $MANIFEST_URL"

# tiny JSON field reader (avoids a hard jq dependency)
jget() { printf '%s' "$manifest" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" | head -1; }

VERSION=$(jget version)
[ -z "${VERSION:-}" ] && die "manifest missing version"
if [ "$VERSION" = "0.0.0" ]; then
  die "no published release of ${PRODUCT} yet (manifest version 0.0.0). Watch ${RAW%/main} for the first release."
fi

# locate asset url for this OS/ARCH using jq if available, else grep the assets block
if command -v jq >/dev/null 2>&1; then
  URL=$(printf '%s' "$manifest" | jq -r --arg o "$OS" --arg a "$ARCH" \
        '.assets[] | select(.os==$o and .arch==$a) | .url' | head -1)
  AVAIL=$(printf '%s' "$manifest" | jq -r '.assets[] | "\(.os)-\(.arch)"' | paste -sd, -)
else
  # best-effort without jq: pull the url whose neighbours match os+arch
  URL=$(printf '%s' "$manifest" | tr -d ' \n' | grep -oE "\\{[^{}]*\"os\":\"$OS\"[^{}]*\"arch\":\"$ARCH\"[^{}]*\}" \
        | grep -oE '"url":"[^"]*"' | head -1 | sed 's/.*"url":"//;s/"//')
  AVAIL=$(printf '%s' "$manifest" | tr -d ' \n' | grep -oE '"os":"[^"]*","arch":"[^"]*"' | sed 's/"os":"//;s/","arch":"/-/;s/"//' | paste -sd, -)
fi

if [ -z "${URL:-}" ]; then
  die "no ${PRODUCT} build for ${OS}-${ARCH} yet. Available now: ${AVAIL:-none}. (track roadmap in the manifest 'planned' list)"
fi
say "found ${PRODUCT} ${VERSION} for ${OS}-${ARCH}"

# ── download + verify ───────────────────────────────────────────────
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
file="$tmp/$(basename "$URL")"
say "downloading…"
curl -fsSL "$URL"          -o "$file"        || die "download failed"
curl -fsSL "${URL}.sha256" -o "$file.sha256" || die "checksum download failed"

# sha256
expected=$(cut -d' ' -f1 < "$file.sha256")
if command -v sha256sum >/dev/null 2>&1; then actual=$(sha256sum "$file" | cut -d' ' -f1)
else actual=$(shasum -a 256 "$file" | cut -d' ' -f1); fi
[ "$expected" = "$actual" ] || die "checksum MISMATCH (expected $expected, got $actual) — aborting"
say "✓ checksum ok"

# signature (PGP, hash-first) — MANDATORY, fail-closed
# ASTIS signs the SHA-256 digest, never the file (zero-knowledge): hash locally,
# hand gpg the digest. This is why a plain `gpg --verify file.asc file` would fail.
need gpg
need openssl
EXPECTED_FP="1F1101A1778EEDFECF22C9A7B4615113F3C05CDB"
curl -fsSL "${URL}.asc" -o "$file.asc" || die "no signature (.asc) for this asset — refusing to install"
curl -fsSL "$PUBKEY_URL" -o "$tmp/astis-signing.asc" || die "cannot fetch signing key"
GNUPGHOME="$tmp/gnupg"; mkdir -p "$GNUPGHOME"; chmod 700 "$GNUPGHOME"; export GNUPGHOME
gpg --batch --quiet --import "$tmp/astis-signing.asc" 2>/dev/null || die "cannot import signing key"
# The key file must hold exactly one primary key, the pinned one.
primaries=$(gpg --batch --with-colons --fingerprint 2>/dev/null \
  | awk -F: '$1 == "pub" { want = 1; next } $1 == "fpr" && want { print $10; want = 0 }')
[ "$primaries" = "$EXPECTED_FP" ] \
  || die "signing key file is not the ASTIS key alone (primary key(s): $(echo $primaries); expected $EXPECTED_FP) — refusing"
# Exactly one good signature, none bad or unverifiable, and VALIDSIG names the pinned
# primary key (last field; the first one is the signing subkey).
rc=0
status=$(openssl dgst -sha256 -binary "$file" \
  | gpg --batch --status-fd 1 --verify "$file.asc" - 2>/dev/null) || rc=$?
n_good=$(printf '%s\n' "$status" | grep -c '^\[GNUPG:\] GOODSIG ' || true)
n_valid=$(printf '%s\n' "$status" | grep -c '^\[GNUPG:\] VALIDSIG ' || true)
n_bad=$(printf '%s\n' "$status" \
  | grep -c -E '^\[GNUPG:\] (BADSIG|ERRSIG|EXPSIG|EXPKEYSIG|REVKEYSIG|NO_PUBKEY) ' || true)
signer=$(printf '%s\n' "$status" | awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print $NF }')
[ "$rc" -eq 0 ] && [ "$n_good" -eq 1 ] && [ "$n_valid" -eq 1 ] && [ "$n_bad" -eq 0 ] \
  && [ "$signer" = "$EXPECTED_FP" ] \
  || die "SIGNATURE verification FAILED (not a good signature by $EXPECTED_FP) — refusing to install"
say "✓ signature ok (PGP $EXPECTED_FP)"

# ── unpack + install ────────────────────────────────────────────────
case "$file" in
  *.tar.gz|*.tgz) tar -xzf "$file" -C "$tmp" ;;
  *.zip)          (cd "$tmp" && unzip -q "$file") ;;
  *) die "unknown archive type: $file";;
esac
binpath=$(find "$tmp" -type f -name "$PRODUCT" -perm -u+x 2>/dev/null | head -1)
[ -z "$binpath" ] && binpath=$(find "$tmp" -type f -name "$PRODUCT" | head -1)
[ -z "$binpath" ] && die "binary '$PRODUCT' not found in archive"

if [ -w "$BIN_DIR" ]; then install -m 0755 "$binpath" "$BIN_DIR/$PRODUCT"
else say "need sudo to write $BIN_DIR"; sudo install -m 0755 "$binpath" "$BIN_DIR/$PRODUCT"; fi

say "✓ installed $PRODUCT $VERSION → $BIN_DIR/$PRODUCT"
"$BIN_DIR/$PRODUCT" --version 2>/dev/null || true
