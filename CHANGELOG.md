# Changelog

All ASTIS binary releases. Every artifact ships a SHA-256 checksum (`.sha256`)
and a detached PGP signature over that SHA-256 digest (`.asc`); the list of
signatures (`dist/SIGNATURES.json`) is itself signed. See [VERIFYING.md](VERIFYING.md)
to verify.

## 2026-12-30 — astis-exec 0.5.0

- **astis-exec 0.5.0** · linux/darwin × amd64/arm64 (Unix-only)
  - **Waits instead of exiting.** While ASTIS does not answer, answers 5xx or 429, or your
    organization's key service is sealed, astis-exec tries again in the same process with the
    same session keys, for up to 5 minutes. `--wait` or `ASTIS_WAIT` sets another limit; `0`
    turns waiting off. An answer that is final, such as a refusal, is reported at once.
  - Says what is wrong in its own settings before it sends anything to ASTIS: a wrong command name,
    an option it does not know, an API URL that is not one, and every sealed value that was cut or
    has a field missing, with the name of its variable.
  - Drops blanks inside an envelope (a value wrapped by hand in YAML).
  - With `--fork`, zeroes its own buffers with the values once the application has started.
  - On Linux, astis-exec makes its own process non-dumpable while it works; the application it
    starts does not inherit this.
- **Before you upgrade.** The application starts only after its secrets are open. A liveness
  probe that fails while astis-exec waits restarts the container, and a restarted container has
  new session keys and is refused until the pod is replaced. Add a `startupProbe` that allows
  for the wait, or set a shorter wait.
- Anything before the `--` that is not an option of astis-exec was passed over by 0.4.0 and is an
  error now. The command after the `--` is not looked into.
- The Workload Secrets API key, the Role for the pod proof and the sealed values stay as they
  were for 0.4.0.
- astis-exec 0.4.0 and 0.2.0 remain available under `dist/`.

## 2026-12-29 — astis-cli 0.8.0

- **astis-cli 0.8.0** · linux/darwin × amd64/arm64, windows × amd64

  New: signing and checking. ASTIS receives a SHA-256, a short statement about the
  release, or the name and digest of an image you approve; your commits, files and
  images stay with you.

  - **Git commits and tags.** `git commit -S` and `git tag -s` are signed with the
    Signing key of your organization, which stays in ASTIS. Set
    `gpg.program astis-cli` once; `astis-cli git-help` has the steps.
  - **A range of commits in a pipeline.** `astis-cli git-verify <from>..<to>` ends
    with 0 only when every commit is good. No API key is needed.
  - **Files.** `astis-cli file-sign <file>` writes `<file>.asc`;
    `astis-cli file-verify <file> --signer <fingerprint>` checks it, without an API key. The signature
    covers the content, not the name of the file.
  - **Container images.** `astis-cli image-release` checks the commits and the base
    images first, then puts the signatures beside the image in its registry, where
    Kyverno looks for them. `image-approve` approves a base image, your own or somebody else's; `image-verify` asks ASTIS whether a release still holds.

  Changed: each job reads an API key from a variable of its own, so that one stolen
  key does not open everything: `ASTIS_SIGN_API_KEY`, `ASTIS_FILE_API_KEY`,
  `ASTIS_RELEASE_API_KEY`, `ASTIS_APPROVE_API_KEY`, `ASTIS_VERIFY_API_KEY`, `ASTIS_SEAL_API_KEY`.
  Sealing still accepts `ASTIS_API_KEY`; nothing else does.

  Known limits:
  - The image commands work for organizations where release signing is switched on.
  - The Windows and macOS files carry the ASTIS signature and no signature of
    Microsoft or Apple, so the system may warn when you open a file that was
    downloaded with a browser.
  - On Windows there is no key store: the key for Git is read from `ASTIS_SIGN_API_KEY`.
  - There is no build for Windows on ARM.
  - GitHub and GitLab show no "Verified" for these commits; check them with
    `git-verify`.
- The files of this release were signed with `astis-cli file-sign`. Earlier ways to
  check a signature work as before: see [VERIFYING.md](VERIFYING.md).
- astis-cli 0.7.0 remains available under `dist/`.

## 2026-12-18 — astis-cli 0.7.0, astis-exec 0.4.0

- **astis-cli 0.7.0** — seal/encrypt CLI · linux/darwin × amd64/arm64, windows × amd64
  - Writes `ASTIS:v3` envelopes by default, bound to the cluster, namespace and
    service account; `--envelope-format v2` writes `ASTIS:v2` for clients that read
    only v2 (Python, Node.js and Java SDKs, Spring Boot starter, astis-exec 0.2.0).
  - `--pin-fingerprint` checks the SHA-256 of the key actually used; 0.6.1 compared
    the fingerprint string the server reported.
- **astis-exec 0.4.0** — pod-side workload unsealer · linux/darwin × amd64/arm64 (Unix-only)
  - Reads `ASTIS:v3` and `ASTIS:v2`.
  - Presents a pod-bound token (TokenRequest) as the pod proof when its service
    account may request one for itself (RBAC); otherwise, by default, it falls back
    to the projected token, which an organization that requires the pod proof
    refuses.
  - Refuses an envelope format it does not know before starting the application.
  - Logs nothing derived from a secret: for each value it opens, only the variable
    name and the envelope format.
- astis-cli 0.6.1 and astis-exec 0.2.0 remain available under `dist/`.
- **Installers and `verify.sh`.** Both accept only a signature over the file's
  SHA-256 digest made by the pinned release signing key. The installers also refuse
  a version below the minimum written into each installer, an asset that is not
  named for the manifest version, a file whose SHA-256 differs from the manifest, and
  (astis-cli, astis-exec) a binary whose `--version` does not report that version.

### Security notes for earlier versions

- **astis-exec 0.2.0** writes to standard error, for every value it opens, the first
  12 hex digits of the value's SHA-256 and its length. Upgrade to astis-exec 0.4.0,
  and treat pod logs collected under 0.2.0 as sensitive: whoever holds them can test
  guesses of a short or guessable value against the hash prefix and the length. If
  those logs were kept or shipped to a log system, consider replacing the short or
  guessable values 0.2.0 opened. Existing envelopes do not need to be sealed again
  because of this.
- **astis-exec 0.2.0** reads only `ASTIS:v2`. It passes an `ASTIS:v3` value to the
  application unchanged and without an error. Upgrade to astis-exec 0.4.0, or seal
  values for 0.2.0 with `astis-cli encrypt --envelope-format v2`.
- **astis-cli 0.6.1** `--pin-fingerprint` compares the pin with the fingerprint string
  the server reports, not with the key the value is sealed to; astis-cli 0.7.0 checks
  the key itself. 0.7.0 writes `ASTIS:v3` by default: for clients that read only
  `ASTIS:v2`, seal with `--envelope-format v2`.

Details: [Security notes for earlier versions](README.md#security-notes-for-earlier-versions).

## 2026-06-25 — initial signed distribution

- **astis-cli 0.6.1** — seal/encrypt CLI · linux/darwin × amd64/arm64, windows × amd64
- **astis-exec 0.2.0** — pod-side workload unsealer · linux/darwin × amd64/arm64 (Unix-only)
- **astis-mcpd 0.1.0** — MCP runtime daemon · linux/darwin × amd64/arm64, windows × amd64

Signed with the release signing key (`ASTIS Signing Key <signing@astis.io>`,
`1F11 01A1 778E EDFE CF22  C9A7 B461 5113 F3C0 5CDB`) through the ASTIS `/v1/sign`
API, which receives only the SHA-256 digest of each file, never the file.
Each signature carries the notations `signer_fingerprint@astis.io`,
`signer_key_url@astis.io` (`https://api.astis.io/public/v1/keys/<fp>`), and the audit
ids `audit@astis.io` and `astis_audit_id@astis.io` for traceability.
