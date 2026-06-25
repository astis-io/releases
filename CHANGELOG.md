# Changelog

All ASTIS binary releases. Every artifact ships a SHA-256 checksum (`.sha256`)
and a detached PGP signature (`.asc`); the manifest (`dist/SIGNATURES.json`) is
itself signed. See [VERIFYING.md](VERIFYING.md) to verify.

## 2026-06-25 — initial signed distribution

- **astis-cli 0.6.1** — seal/encrypt CLI · linux/darwin/windows × amd64/arm64
- **astis-exec 0.2.0** — pod-side workload unsealer · linux/darwin × amd64/arm64 (Unix-only)
- **astis-mcpd 0.1.0** — MCP runtime daemon · linux/darwin/windows × amd64/arm64

Signed by the ASTIS Signing Key
`1F11 01A1 778E EDFE CF22  C9A7 B461 5113 F3C0 5CDB` via the ASTIS `/v1/sign`
zero-knowledge API (the signer never sees the file — only its SHA-256).
Signatures embed `signer_fingerprint`, a live `signer_key_url`
(`https://api.astis.io/public/v1/keys/<fp>`), and an `audit_id` for traceability.
