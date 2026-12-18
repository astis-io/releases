#!/bin/sh
# ASTIS release self-audit. Run from the repo root, BEFORE and AFTER publishing.
#
#   ./scripts/release-audit.sh
#   RAW_SMOKE=1 ./scripts/release-audit.sh    # also probe the live raw URLs (post-publish)
#
# Checks, in order:
#   1. every artifact's sha256 == its .sha256 sidecar
#   2. every .asc is a good signature over its file's SHA-256 digest by the pinned
#      release signing key:
#      the key file must hold exactly that one primary key, and each signature's
#      VALIDSIG must name it
#   3. dist/SIGNATURES.json is valid JSON and its count == number of .asc files
#   4. sh -n every install/*.sh
#   5. each installer's MIN_VERSION is not above the version its manifest names, and
#      every manifest asset is dist/<product>/v<version>/<product>-<version>-<os>-<arch>.<ext>
#      in this repository, with its .sha256 and .asc, and the SHA-256 the manifest gives
#   6. (RAW_SMOKE=1 only) one artifact + its .sha256 return HTTP 200 from raw.githubusercontent
#
# Exits non-zero on the first category that fails (errors are collected within a
# category so you see all of them). ASTIS signs the SHA-256 digest, never the
# file, so verification hashes locally and hands gpg only the digest.
set -eu

EXPECTED_FP="1F1101A1778EEDFECF22C9A7B4615113F3C05CDB"
REPO="astis-io/releases"
RAW="https://raw.githubusercontent.com/${REPO}/main"
PUBKEY="astis-signing.asc"
SIGFILE="dist/SIGNATURES.json"

fail=0
note_fail() { fail=$((fail + 1)); printf 'FAIL  %s\n' "$*"; }
need() { command -v "$1" >/dev/null 2>&1 || { printf 'ERROR: missing required tool: %s\n' "$1" >&2; exit 2; }; }

need gpg
need openssl
need find
[ -d dist ] || { printf 'ERROR: run from the repo root (no ./dist)\n' >&2; exit 2; }
[ -f "$PUBKEY" ] || { printf 'ERROR: release signing key file not found: %s\n' "$PUBKEY" >&2; exit 2; }

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# One workdir for the temp GNUPGHOME and the file lists. Listing into a file and
# looping with `while read` (instead of `for x in $(find ...)`) keeps the loop
# body in this shell — so the counters below persist — and avoids word-splitting.
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
find dist -name '*.sha256' 2>/dev/null | sort > "$WORK/sha.list"
find dist -name '*.asc'    2>/dev/null | sort > "$WORK/asc.list"

# ── 1. checksums ────────────────────────────────────────────────────
printf '== 1. sha256 sidecars ==\n'
n_sha=0
while IFS= read -r s; do
  [ -n "$s" ] || continue
  artifact="${s%.sha256}"
  [ -f "$artifact" ] || { note_fail "missing artifact for $s"; continue; }
  expected=$(cut -d' ' -f1 < "$s")
  actual=$(sha256_of "$artifact")
  if [ "$expected" = "$actual" ]; then
    n_sha=$((n_sha + 1))
  else
    note_fail "checksum mismatch: ${artifact#dist/} (sidecar $expected, actual $actual)"
  fi
done < "$WORK/sha.list"
printf '   %s artifact(s) matched their .sha256\n' "$n_sha"

# ── 2. signatures ───────────────────────────────────────────────────
printf '== 2. PGP signatures (pinned to %s) ==\n' "$EXPECTED_FP"
GNUPGHOME="$WORK/gnupg"
mkdir -p "$GNUPGHOME"
chmod 700 "$GNUPGHOME"
export GNUPGHOME
if gpg --batch --quiet --import "$PUBKEY" 2>/dev/null; then
  primaries=$(gpg --batch --with-colons --fingerprint 2>/dev/null \
    | awk -F: '$1 == "pub" { want = 1; next } $1 == "fpr" && want { print $10; want = 0 }')
  if [ "$primaries" != "$EXPECTED_FP" ]; then
    note_fail "$PUBKEY must hold exactly the pinned key (primary key(s): $(echo $primaries); expected $EXPECTED_FP)"
  fi
else
  note_fail "cannot import the release signing key file $PUBKEY"
fi
# good_sig_by_pin <gpg exit> <status lines>: exactly one good signature, none bad or
# unverifiable, and VALIDSIG names the pinned primary key (last field).
good_sig_by_pin() {
  [ "$1" -eq 0 ] || return 1
  [ "$(printf '%s\n' "$2" | grep -c '^\[GNUPG:\] GOODSIG ' || true)" -eq 1 ] || return 1
  [ "$(printf '%s\n' "$2" | grep -c '^\[GNUPG:\] VALIDSIG ' || true)" -eq 1 ] || return 1
  [ "$(printf '%s\n' "$2" | grep -c -E '^\[GNUPG:\] (BADSIG|ERRSIG|EXPSIG|EXPKEYSIG|REVKEYSIG|NO_PUBKEY) ' || true)" -eq 0 ] || return 1
  [ "$(printf '%s\n' "$2" | awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print $NF }')" = "$EXPECTED_FP" ]
}
n_asc=0
n_ok=0
while IFS= read -r asc; do
  [ -n "$asc" ] || continue
  n_asc=$((n_asc + 1))
  artifact="${asc%.asc}"
  [ -f "$artifact" ] || { note_fail "missing artifact for $asc"; continue; }
  rc=0
  status=$(openssl dgst -sha256 -binary "$artifact" \
    | gpg --batch --status-fd 1 --verify "$asc" - 2>/dev/null) || rc=$?
  if good_sig_by_pin "$rc" "$status"; then
    n_ok=$((n_ok + 1))
  else
    note_fail "no good signature over the SHA-256 digest by $EXPECTED_FP: ${asc#dist/}"
  fi
done < "$WORK/asc.list"
printf '   %s/%s signature(s) verified\n' "$n_ok" "$n_asc"

# ── 3. SIGNATURES.json ──────────────────────────────────────────────
printf '== 3. %s ==\n' "$SIGFILE"
if [ ! -f "$SIGFILE" ]; then
  note_fail "missing $SIGFILE"
elif command -v jq >/dev/null 2>&1; then
  if jq empty "$SIGFILE" 2>/dev/null; then
    declared=$(jq -r '.count' "$SIGFILE")
    arrlen=$(jq -r '.signatures | length' "$SIGFILE")
    # count artifact signatures only — the detached manifest sig (SIGNATURES.json.asc)
    # is itself a .asc but is not one of the catalogued artifact signatures.
    n_artifact=$(grep -vc '/SIGNATURES\.json\.asc$' "$WORK/asc.list")
    if [ "$declared" != "$n_artifact" ]; then
      note_fail "SIGNATURES.json count=$declared but found $n_artifact artifact .asc files"
    elif [ "$declared" != "$arrlen" ]; then
      note_fail "SIGNATURES.json count=$declared != signatures length=$arrlen"
    else
      printf '   valid JSON, count=%s == .asc files == array length\n' "$declared"
    fi
  else
    note_fail "$SIGFILE is not valid JSON"
  fi
else
  # no jq: validate JSON via python, count entries by counting .asc files only
  if python3 -c "import json,sys; json.load(open('$SIGFILE'))" 2>/dev/null; then
    printf '   valid JSON (jq absent — count check needs jq, skipped)\n'
  else
    note_fail "$SIGFILE is not valid JSON"
  fi
fi

# ── 4. installer syntax ─────────────────────────────────────────────
printf '== 4. install/*.sh syntax ==\n'
n_inst=0
for sh in install/*.sh; do
  [ -f "$sh" ] || continue
  n_inst=$((n_inst + 1))
  if ! sh -n "$sh" 2>/dev/null; then
    note_fail "sh -n failed: $sh"
  fi
done
printf '   %s installer(s) parsed\n' "$n_inst"

# ── 5. installer floors and manifest assets ─────────────────────────
printf '== 5. installer floors and manifest assets ==\n'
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
is_version() {
  printf '%s\n' "$1" | grep -Eq '^(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})$'
}
if ! command -v jq >/dev/null 2>&1; then
  note_fail "jq is required for the installer and manifest checks"
else
  for sh in install/*.sh; do
    [ -f "$sh" ] || continue
    product=$(sed -n 's/^PRODUCT="\([^"]*\)"$/\1/p' "$sh")
    floor=$(sed -n 's/^MIN_VERSION="\([^"]*\)"$/\1/p' "$sh")
    m="manifests/$product/latest.json"
    if [ -z "$product" ] || ! is_version "$floor"; then
      note_fail "$sh: no PRODUCT, or no MIN_VERSION of the form X.Y.Z"; continue
    fi
    [ -f "$m" ] || { note_fail "$sh: manifest $m not found"; continue; }
    version=$(jq -r '.version' "$m")
    if ! is_version "$version"; then
      note_fail "$m: version '$version' is not of the form X.Y.Z"
    elif version_lt "$version" "$floor"; then
      note_fail "$sh accepts only $product $floor or later, but $m names $version. Add the $product $floor artifacts, signatures and manifest before publishing; until then this installer refuses to install."
    else
      printf '   %s: floor %s, manifest %s\n' "$sh" "$floor" "$version"
    fi
  done
  n_assets=0
  for m in manifests/*/latest.json; do
    [ -f "$m" ] || continue
    product=$(jq -r '.product' "$m")
    version=$(jq -r '.version' "$m")
    if [ "$product" != "$(basename "$(dirname "$m")")" ]; then
      note_fail "$m: product '$product' does not match its directory"; continue
    fi
    [ "$version" = "0.0.0" ] && continue
    jq -r '.assets[] | "\(.os)|\(.arch)|\(.ext)|\(.url)|\(.sha256 // "")"' "$m" > "$WORK/assets.list"
    while IFS='|' read -r os arch ext url sha; do
      n_assets=$((n_assets + 1))
      rel="dist/$product/v$version/$product-$version-$os-$arch.$ext"
      [ "$url" = "$RAW/$rel" ] || note_fail "$m: asset URL $url is not $RAW/$rel"
      if [ ! -f "$rel" ]; then
        note_fail "$m: $rel is not in this repository"; continue
      fi
      { [ -f "$rel.sha256" ] && [ -f "$rel.asc" ]; } || note_fail "$m: $rel has no .sha256 or no .asc"
      [ "$(sha256_of "$rel")" = "$sha" ] || note_fail "$m: SHA-256 of $rel is not the one in the manifest"
    done < "$WORK/assets.list"
  done
  printf '   %s manifest asset(s) checked\n' "$n_assets"
fi

# ── 6. raw smoke (opt-in, post-publish) ─────────────────────────────
if [ "${RAW_SMOKE:-0}" = "1" ]; then
  printf '== 6. raw.githubusercontent smoke (post-publish) ==\n'
  need curl
  one=$(find dist -name '*.tar.gz' | sort | head -1)
  if [ -z "$one" ]; then
    note_fail "no artifact found to smoke-test"
  else
    rel="${one#dist/}"
    for u in "${RAW}/dist/${rel}" "${RAW}/dist/${rel}.sha256"; do
      code=$(curl -fsS -o /dev/null -w '%{http_code}' "$u" 2>/dev/null || echo 000)
      if [ "$code" = "200" ]; then
        printf '   200  %s\n' "$u"
      else
        note_fail "HTTP $code for $u"
      fi
    done
  fi
else
  printf '== 6. raw smoke == SKIPPED (set RAW_SMOKE=1 to run this post-publish check)\n'
fi

# ── summary ─────────────────────────────────────────────────────────
printf '\n'
if [ "$fail" -eq 0 ]; then
  printf 'PASS: release audit clean (%s artifacts, %s signatures, %s installers)\n' "$n_sha" "$n_ok" "$n_inst"
  exit 0
else
  printf 'FAIL: %s problem(s) found — see above\n' "$fail"
  exit 1
fi
