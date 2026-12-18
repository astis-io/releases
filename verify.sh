#!/bin/sh
# Verify an ASTIS release artifact: its detached PGP signature over the file's SHA-256
# digest must be good AND made by the release signing key, fingerprint
#   1F1101A1778EEDFECF22C9A7B4615113F3C05CDB
# A good signature by any other key is rejected.
#
# ASTIS signs the SHA-256 digest of the file, not the file itself, so this script hashes
# the artifact locally and hands only the 32-byte digest to gpg. That is also why
# `gpg --verify file.asc file` reports BAD: gpg would hash the whole file.
#
# Only astis-signing.asc (from this repository, next to this script; or the file named by
# ASTIS_SIGNING_KEY) is imported, into a temporary keyring that is deleted afterwards.
# Your own keyring is neither read nor changed.
#
#   usage:  ./verify.sh <artifact>          # expects <artifact>.asc beside it
#   e.g.    ./verify.sh dist/astis-exec/v0.4.0/astis-exec-0.4.0-linux-amd64.tar.gz
#
# Exit status: 0 verified; 1 not verified; 2 usage or missing file; 3 missing tool.
set -eu

EXPECTED_FP="1F1101A1778EEDFECF22C9A7B4615113F3C05CDB"

f="${1:-}"
case "$f" in
  ""|-h|--help) echo "usage: ./verify.sh <artifact>   # expects <artifact>.asc beside it"; exit 2 ;;
esac
[ -f "$f" ]     || { echo "no such file: $f" >&2; exit 2; }
[ -f "$f.asc" ] || { echo "missing signature: $f.asc" >&2; exit 2; }
command -v openssl >/dev/null 2>&1 || { echo "need: openssl" >&2; exit 3; }
command -v gpg     >/dev/null 2>&1 || { echo "need: gpg" >&2; exit 3; }

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
key="${ASTIS_SIGNING_KEY:-$here/astis-signing.asc}"
[ -f "$key" ] || { echo "release signing key file not found: $key (astis-signing.asc from this repository)" >&2; exit 2; }

work=$(mktemp -d)
GNUPGHOME="$work/gnupg"
export GNUPGHOME
cleanup() {
  if command -v gpgconf >/dev/null 2>&1; then
    gpgconf --homedir "$GNUPGHOME" --kill all >/dev/null 2>&1 || true
  fi
  rm -rf "$work" || true
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -m 700 "$GNUPGHOME"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

# 1. The key file must hold exactly one primary key, the pinned one.
gpg --batch --quiet --import "$key" 2>/dev/null || fail "cannot import the release signing key file $key"
primaries=$(gpg --batch --with-colons --fingerprint 2>/dev/null \
  | awk -F: '$1 == "pub" { want = 1; next } $1 == "fpr" && want { print $10; want = 0 }')
[ "$primaries" = "$EXPECTED_FP" ] \
  || fail "$key is not the release signing key alone (primary key(s): $(echo $primaries); expected $EXPECTED_FP)"

# 2. The signature over the local SHA-256 digest must be good, and the only one, and its
#    VALIDSIG line must name the pinned primary key (last field; the first is the subkey).
rc=0
status=$(openssl dgst -sha256 -binary "$f" \
  | gpg --batch --status-fd 1 --verify "$f.asc" - 2>"$work/gpg.log") || rc=$?
cat "$work/gpg.log" >&2
n_good=$(printf '%s\n' "$status" | grep -c '^\[GNUPG:\] GOODSIG ' || true)
n_valid=$(printf '%s\n' "$status" | grep -c '^\[GNUPG:\] VALIDSIG ' || true)
n_bad=$(printf '%s\n' "$status" \
  | grep -c -E '^\[GNUPG:\] (BADSIG|ERRSIG|EXPSIG|EXPKEYSIG|REVKEYSIG|NO_PUBKEY) ' || true)
signer=$(printf '%s\n' "$status" | awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print $NF }')

if [ "$rc" -eq 0 ] && [ "$n_good" -eq 1 ] && [ "$n_valid" -eq 1 ] && [ "$n_bad" -eq 0 ] \
   && [ "$signer" = "$EXPECTED_FP" ]; then
  printf 'OK: %s: good signature over its SHA-256 digest by the release signing key %s\n' "$f" "$EXPECTED_FP"
  exit 0
fi
fail "$f: no good signature over its SHA-256 digest by the release signing key $EXPECTED_FP (gpg exit $rc, signed by: ${signer:-unknown key})"
