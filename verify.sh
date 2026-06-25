#!/bin/sh
# Verify an ASTIS-signed release artifact (hash-first / zero-knowledge signing).
#
# ASTIS signs the SHA-256 digest of the file, never the file itself: the signer
# (CVS) never sees your content. So we hash the artifact locally and hand ONLY
# the 32-byte digest to gpg. This is also why `gpg --verify file.asc file` does
# NOT work — gpg would hash the whole file, but the signature is over the digest.
#
#   one-time:  gpg --import ASTIS-io-signing-pubkey.asc
#   verify:    ./verify.sh astis-exec-0.2.0-linux-amd64.tar.gz
set -eu
f="${1:-}"
case "$f" in
  ""|-h|--help) echo "usage: ./verify.sh <artifact>   # expects <artifact>.asc beside it"; exit 2 ;;
esac
[ -f "$f" ]     || { echo "no such file: $f" >&2; exit 2; }
[ -f "$f.asc" ] || { echo "missing signature: $f.asc" >&2; exit 2; }
command -v openssl >/dev/null 2>&1 || { echo "need: openssl" >&2; exit 3; }
command -v gpg     >/dev/null 2>&1 || { echo "need: gpg (and: gpg --import ASTIS-io-signing-pubkey.asc)" >&2; exit 3; }
openssl dgst -sha256 -binary "$f" | gpg --verify "$f.asc" -
