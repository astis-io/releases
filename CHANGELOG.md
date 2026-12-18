# Changelog

All ASTIS binary releases. Every artifact ships a SHA-256 checksum (`.sha256`)
and a detached PGP signature (`.asc`); the manifest (`dist/SIGNATURES.json`) is
itself signed. See [VERIFYING.md](VERIFYING.md) to verify.

## 2026-12-18 — security notes for earlier versions

- **astis-exec 0.2.0** writes to standard error, for every value it opens, the first
  12 hex digits of the value's SHA-256 and its length. Upgrade to astis-exec 0.4.0,
  and treat pod logs collected under 0.2.0 as sensitive: whoever holds them can test
  guesses of a short or guessable value against the hash prefix and the length.
- **astis-exec 0.2.0** reads only `ASTIS:v2`. It passes an `ASTIS:v3` value to the
  application unchanged and without an error. Upgrade to astis-exec 0.4.0, or seal
  values for 0.2.0 with `astis-cli encrypt --envelope-format v2`.
- **astis-cli 0.6.1** `--pin-fingerprint` compares the pin with the fingerprint string
  the server reports, not with the key the value is sealed to; astis-cli 0.7.0 checks
  the key itself.

Details: [Security notes for earlier versions](README.md#security-notes-for-earlier-versions).

## 2026-06-25 — initial signed distribution

- **astis-cli 0.6.1** — seal/encrypt CLI · linux/darwin/windows × amd64/arm64
- **astis-exec 0.2.0** — pod-side workload unsealer · linux/darwin × amd64/arm64 (Unix-only)
- **astis-mcpd 0.1.0** — MCP runtime daemon · linux/darwin/windows × amd64/arm64

Signed by the ASTIS Signing Key
`1F11 01A1 778E EDFE CF22  C9A7 B461 5113 F3C0 5CDB` via the ASTIS `/v1/sign`
zero-knowledge API (the signer never sees the file — only its SHA-256).
Signatures embed `signer_fingerprint`, a live `signer_key_url`
(`https://api.astis.io/public/v1/keys/<fp>`), and an `audit_id` for traceability.
