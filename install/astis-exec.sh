#!/bin/sh
# ASTIS installer — astis-exec
# Usage:  curl -fsSL https://raw.githubusercontent.com/astis-io/releases/main/install/astis-exec.sh | sh
#
# Detects OS/arch, reads the manifest (version, asset URL and SHA-256; the manifest is
# not signed), downloads the matching asset and installs it to a bin dir. Fail-closed:
# it refuses to install unless
#   - the manifest version is at least MIN_VERSION below, and the asset is named
#     <product>-<version>-<os>-<arch>.tar.gz for that version;
#   - the SHA-256 of the downloaded file equals the one in the manifest and in the
#     .sha256 file next to it;
#   - the detached PGP signature over that SHA-256 digest is good and made by the
#     release signing key pinned below (gpg and openssl are required);
#   - the unpacked binary, run with --version, reports that same version.
set -eu

PRODUCT="astis-exec"
# Lowest version this installer accepts, whatever the manifest says. Raised at each
# release, so that a manifest cannot steer the installer to an older signed build.
MIN_VERSION="0.4.0"
# yes: run the unpacked binary with --version and refuse unless it prints
# "<product> <version>". astis-mcpd 0.1.0 has no --version flag, so its installer says no.
CHECK_VERSION="yes"
REPO="astis-io/releases"
# ASTIS_RELEASES_URL replaces the base URL of the manifest and the key file (default:
# this repository on raw.githubusercontent.com). A local copy can be given as
# file:///path/to/releases; its manifests still name the GitHub asset URLs unless
# you edit them. The manifest found there chooses the version and the asset URLs.
# The checks below still apply: the key file must hold only the pinned release
# signing key, and the build must be signed by it, be named for that version, be no
# lower than MIN_VERSION and, where CHECK_VERSION is yes, report that version. Such
# a copy can still withhold a newer release or offer any signed build from
# MIN_VERSION up: point it only at a copy you trust.
RAW="${ASTIS_RELEASES_URL:-https://raw.githubusercontent.com/${REPO}/main}"
MANIFEST_URL="${RAW}/manifests/${PRODUCT}/latest.json"
PUBKEY_URL="${RAW}/astis-signing.asc"
BIN_DIR="${ASTIS_BIN_DIR:-/usr/local/bin}"

say()  { printf '%s\n' "[$PRODUCT] $*"; }
die()  { printf '%s\n' "[$PRODUCT] ERROR: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing required tool: $1"; }

# version_lt A B: true if version A is lower than version B (both X.Y.Z, decimal).
version_lt() {
  va=$1; vb=$2
  for _ in 1 2 3; do
    xa=${va%%.*}; xb=${vb%%.*}
    [ "$xa" -lt "$xb" ] && return 0
    [ "$xa" -gt "$xb" ] && return 1
    va=${va#*.}; vb=${vb#*.}
  done
  return 1
}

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
printf '%s\n' "$VERSION" | grep -Eq '^(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})$' \
  || die "manifest version '$VERSION' is not of the form X.Y.Z — refusing"
if [ "$VERSION" = "0.0.0" ]; then
  die "no published release of ${PRODUCT} yet (manifest version 0.0.0). Watch ${RAW%/main} for the first release."
fi
if version_lt "$VERSION" "$MIN_VERSION"; then
  die "the manifest offers ${PRODUCT} ${VERSION}, older than ${MIN_VERSION}, the lowest version this installer accepts — refusing"
fi

# locate the asset (url, sha256) for this OS/ARCH using jq if available, else grep the assets block
if command -v jq >/dev/null 2>&1; then
  URL=$(printf '%s' "$manifest" | jq -r --arg o "$OS" --arg a "$ARCH" \
        '[.assets[] | select(.os==$o and .arch==$a)][0].url // empty') || die "cannot parse manifest"
  SHA256=$(printf '%s' "$manifest" | jq -r --arg o "$OS" --arg a "$ARCH" \
        '[.assets[] | select(.os==$o and .arch==$a)][0].sha256 // empty') || die "cannot parse manifest"
  AVAIL=$(printf '%s' "$manifest" | jq -r '.assets[] | "\(.os)-\(.arch)"' | paste -sd, -)
else
  # best-effort without jq: take the first asset object whose os+arch match
  asset=$(printf '%s' "$manifest" | tr -d ' \n' | grep -oE "\\{[^{}]*\"os\":\"$OS\"[^{}]*\"arch\":\"$ARCH\"[^{}]*\}" | head -1)
  URL=$(printf '%s' "$asset" | grep -oE '"url":"[^"]*"' | head -1 | sed 's/.*"url":"//;s/"//')
  SHA256=$(printf '%s' "$asset" | grep -oE '"sha256":"[^"]*"' | head -1 | sed 's/.*"sha256":"//;s/"//')
  AVAIL=$(printf '%s' "$manifest" | tr -d ' \n' | grep -oE '"os":"[^"]*","arch":"[^"]*"' | sed 's/"os":"//;s/","arch":"/-/;s/"//' | paste -sd, -)
fi

if [ -z "${URL:-}" ]; then
  die "no ${PRODUCT} build for ${OS}-${ARCH} yet. Available now: ${AVAIL:-none}. (track roadmap in the manifest 'planned' list)"
fi
NAME="${PRODUCT}-${VERSION}-${OS}-${ARCH}.tar.gz"
[ "$(basename "$URL")" = "$NAME" ] \
  || die "the manifest names ${PRODUCT} ${VERSION} but its asset is '$(basename "$URL")', not '$NAME' — refusing"
printf '%s\n' "${SHA256:-}" | grep -Eq '^[0-9a-f]{64}$' \
  || die "the manifest has no valid sha256 for ${NAME} — refusing"
say "found ${PRODUCT} ${VERSION} for ${OS}-${ARCH}"

# ── download + verify ───────────────────────────────────────────────
tmp=$(mktemp -d "${TMPDIR:-/tmp}/astis.XXXXXX") || die "cannot create a temporary directory"
# On exit, stop the version check if it is still running and the gpg helpers
# (gpg-agent, keyboxd, ...) started for the temporary keyring, then delete it. Only
# that keyring is named: your own gpg is left alone.
cleanup() {
  if [ -n "${vpid:-}" ]; then kill "$vpid" 2>/dev/null || true; fi
  if [ -d "$tmp/gnupg" ] && command -v gpgconf >/dev/null 2>&1; then
    gpgconf --homedir "$tmp/gnupg" --kill all >/dev/null 2>&1 || true
  fi
  rm -rf "$tmp" || true
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
file="$tmp/$NAME"
say "downloading…"
curl -fsSL "$URL"          -o "$file"        || die "download failed"
curl -fsSL "${URL}.sha256" -o "$file.sha256" || die "checksum download failed"

# sha256: must equal the manifest entry and the .sha256 file
if command -v sha256sum >/dev/null 2>&1; then actual=$(sha256sum "$file" | cut -d' ' -f1)
else actual=$(shasum -a 256 "$file" | cut -d' ' -f1); fi
[ "$actual" = "$SHA256" ] \
  || die "SHA-256 of the download ($actual) is not the one in the manifest ($SHA256) — refusing"
expected=$(cut -d' ' -f1 < "$file.sha256")
[ "$expected" = "$actual" ] || die "checksum MISMATCH (expected $expected, got $actual) — aborting"
say "✓ SHA-256 matches the manifest and the .sha256 file"

# PGP signature over the SHA-256 digest — MANDATORY, fail-closed
# ASTIS signs the SHA-256 digest of each file, never the file itself: the signing
# service receives only the digest. So hash locally and hand gpg the digest; a plain
# `gpg --verify file.asc file` would fail.
need gpg
need openssl
EXPECTED_FP="1F1101A1778EEDFECF22C9A7B4615113F3C05CDB"
curl -fsSL "${URL}.asc" -o "$file.asc" || die "no signature (.asc) for this asset — refusing to install"
curl -fsSL "$PUBKEY_URL" -o "$tmp/astis-signing.asc" || die "cannot fetch the release signing key"
GNUPGHOME="$tmp/gnupg"; mkdir -p "$GNUPGHOME"; chmod 700 "$GNUPGHOME"; export GNUPGHOME
if ! gpg --batch --quiet --import "$tmp/astis-signing.asc" 2>/dev/null; then
  # gpg may create its sockets inside the keyring directory, and a socket path is
  # limited to about 100 bytes, so a long TMPDIR can make the import fail.
  [ "${#GNUPGHOME}" -le 80 ] \
    || die "cannot import the release signing key: the temporary keyring path ($GNUPGHOME, ${#GNUPGHOME} characters) may be too long for gpg's sockets; set TMPDIR to a shorter directory, such as /tmp"
  die "cannot import the release signing key"
fi
# The key file must hold exactly one primary key, the pinned one.
primaries=$(gpg --batch --with-colons --fingerprint 2>/dev/null \
  | awk -F: '$1 == "pub" { want = 1; next } $1 == "fpr" && want { print $10; want = 0 }')
[ "$primaries" = "$EXPECTED_FP" ] \
  || die "the key file is not the release signing key alone (primary key(s): $(echo $primaries); expected $EXPECTED_FP) — refusing"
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
  || die "SIGNATURE verification FAILED: no good signature over the SHA-256 digest by the release signing key $EXPECTED_FP — refusing to install"
say "✓ signature over the SHA-256 digest ok (release signing key $EXPECTED_FP)"

# ── unpack + confirm the version + install ──────────────────────────
tar -xzf "$file" -C "$tmp" || die "cannot unpack $NAME"
binpath=$(find "$tmp" -type f -name "$PRODUCT" -perm -u+x 2>/dev/null | head -1)
[ -z "$binpath" ] && binpath=$(find "$tmp" -type f -name "$PRODUCT" | head -1)
[ -z "$binpath" ] && die "binary '$PRODUCT' not found in archive"

if [ "$CHECK_VERSION" = "yes" ]; then
  # Run the unpacked binary before installing it; give it at most 20 seconds. A
  # background command already reads /dev/null; an explicit "</dev/null" here would
  # break bash 3.2 when this script is itself read from standard input.
  "$binpath" --version >"$tmp/version.out" 2>/dev/null &
  vpid=$!
  n=0
  while kill -0 "$vpid" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 20 ]; then
      kill "$vpid" 2>/dev/null || true
      die "'$PRODUCT --version' did not finish within 20 seconds — refusing"
    fi
    sleep 1
  done
  vrc=0
  wait "$vpid" || vrc=$?
  vpid=
  [ "$vrc" -eq 0 ] || die "cannot run the unpacked binary to confirm its version (exit $vrc). Usual causes: a build for another platform, or a temporary directory mounted noexec (then set TMPDIR to another directory) — refusing"
  reported=$(head -n 1 "$tmp/version.out" | tr -d '\r')
  [ "$reported" = "$PRODUCT $VERSION" ] \
    || die "the unpacked binary reports '$reported', not '$PRODUCT $VERSION' — refusing"
  installed=$reported
else
  installed="$PRODUCT $VERSION (version as named by the manifest; this build cannot report its own)"
fi

if [ -w "$BIN_DIR" ]; then install -m 0755 "$binpath" "$BIN_DIR/$PRODUCT"
else say "need sudo to write $BIN_DIR"; sudo install -m 0755 "$binpath" "$BIN_DIR/$PRODUCT"; fi

say "✓ installed $installed → $BIN_DIR/$PRODUCT"
