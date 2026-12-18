# ASTIS Releases — signed binaries for ASTIS tools

ASTIS is a cryptographic trust layer: it protects your business data and proves it is
authentic — without storing it or reading it. This repository is the official download
index for the ASTIS command-line tools and daemon. Every artifact is checksummed and
signed, and you can verify it yourself without an ASTIS account — see
[VERIFYING.md](VERIFYING.md). Full documentation: <https://astis.io/docs>.
Licensing: [LICENSE](LICENSE).

| Tool | What it is for | Product page |
|---|---|---|
| **astis-cli** | Seal/encrypt CLI; seals secrets on your machine for [ASTIS Workload Secrets](https://astis.io/workload-secrets) (0.7.0 writes `ASTIS:v3` by default and `ASTIS:v2` with `--envelope-format v2`; see [which clients read which](#which-clients-read-astisv3-and-which-need-astisv2)) | <https://astis.io/workload-secrets/quickstart> |
| **astis-exec** | Pod-side unsealer: decrypts sealed environment values in the pod's RAM, then runs your unmodified app | <https://astis.io/workload-secrets> |
| **astis-mcpd** | Self-hosted runtime of [ASTIS MCP](https://astis.io/mcp) for agent crypto operations in your own infrastructure | <https://astis.io/mcp> |

> Binaries live in **`dist/<product>/v<version>/`** and are served directly over
> `raw.githubusercontent.com` (the install scripts and docs download from there).
> The machine-readable source of truth for "what exists right now" is
> `manifests/<product>/latest.json`; it lists each asset's URL and SHA-256, but it
> is not signed. Each binary ships a `.sha256` and a detached PGP signature over its
> SHA-256 digest (`.asc`). `./verify.sh` accepts a file only if that signature is good
> and made by the release signing key `1F1101A1778EEDFECF22C9A7B4615113F3C05CDB`.

## Products & platform coverage

Coverage fills in over time; a blank cell means "not built yet" (planned), not broken.

| Product | linux-amd64 | linux-arm64 | darwin-amd64 | darwin-arm64 | windows-amd64 |
|---|:--:|:--:|:--:|:--:|:--:|
| **astis-cli** (seal/encrypt CLI) | ✅ | ✅ | ✅ | ✅ | ✅ |
| **astis-mcpd** (MCP runtime daemon) | ✅ | ✅ | ✅ | ✅ | ✅ |
| **astis-exec** (workload unsealer) | ✅ | ✅ | ✅ | ✅ | n/a¹ |

¹ **astis-exec is Unix-only by design.** It unseals secrets into a pod and then
*becomes* the workload via `execve(2)` (a single-process, no-fork handoff), and it
reaps children with Unix `waitpid`/`WNOHANG`. Windows has no `execve`/`WNOHANG`
equivalent, and astis-exec only ever runs as a Linux container entrypoint — so a
Windows build is neither possible nor needed. Use astis-cli on Windows for sealing.

*(`manifests/<product>/latest.json` is the source of truth — this table tracks it)*

## Install (one-liners)

Each installer detects your OS/arch, reads `manifests/<product>/latest.json`,
downloads the matching asset, and **fails closed**. It installs only if all of
these hold:

- the manifest names a version no lower than the minimum written into the
  installer, and the asset is named `<product>-<version>-<os>-<arch>.tar.gz` for
  that version;
- the SHA-256 of the downloaded file equals the one in the manifest and in the
  `.sha256` file;
- the detached PGP signature over that SHA-256 digest is good and made by the
  pinned release signing key (`gpg` and `openssl` are required);
- the unpacked binary, run with `--version`, reports that same version. astis-mcpd
  0.1.0 cannot report its version, so its installer skips this last check.

```sh
# astis-cli — seal/encrypt CLI:
curl -fsSL https://raw.githubusercontent.com/astis-io/releases/main/install/astis-cli.sh | sh

# astis-exec — pod-side unsealer (Unix-only container entrypoint):
curl -fsSL https://raw.githubusercontent.com/astis-io/releases/main/install/astis-exec.sh | sh

# astis-mcpd — MCP runtime daemon:
curl -fsSL https://raw.githubusercontent.com/astis-io/releases/main/install/astis-mcpd.sh | sh
```

If there's no build for your platform yet, the installer tells you exactly which
platforms are available — it never leaves you with a broken download.

## Security notes for earlier versions

Earlier builds stay in `dist/`. If you run one of these, read its note.

**astis-exec 0.2.0**

- For every value it opens, it writes the first 12 hex digits of the value's SHA-256
  and the value's length to standard error:
  `[astis-exec] unsealed <NAME> (sha256=<12 hex digits>, <length> bytes)`. Upgrade to
  astis-exec 0.4.0, which logs, for each value it opens, only the variable name and
  the envelope format. Treat pod logs collected while 0.2.0 was running as sensitive:
  whoever holds them can test guesses of a short or guessable value, such as a PIN or
  a dictionary word, against the hash prefix and the length. For a long random value
  the prefix is of no practical help. If those logs were kept, or shipped to a log
  system, consider replacing the short or guessable values that 0.2.0 opened. The
  envelopes themselves are not affected: values you keep do not need to be sealed
  again, and astis-exec 0.4.0 reads the existing `ASTIS:v2` envelopes.
- It reads only `ASTIS:v2` envelopes. An `ASTIS:v3` value, which astis-cli 0.7.0
  writes by default, is passed to the application unchanged and without an error, so
  the application receives the sealed string instead of the secret. Upgrade to
  astis-exec 0.4.0, or seal values for 0.2.0 with
  `astis-cli encrypt --envelope-format v2`.

**astis-cli 0.6.1**

- `--pin-fingerprint` compares the pin with the fingerprint string the server
  reports; it does not check the key the value is then sealed to. astis-cli 0.7.0
  computes the fingerprint of that key itself (the hex SHA-256 of the raw X25519
  public key) and compares it with the pin. If you rely on the pin, use 0.7.0. Note
  that 0.7.0 writes `ASTIS:v3` by default: for pods whose client reads only
  `ASTIS:v2` (astis-exec 0.2.0, the Python, Node.js and Java SDKs, the Spring Boot
  starter; see [which clients read which](#which-clients-read-astisv3-and-which-need-astisv2)),
  seal with `astis-cli encrypt --envelope-format v2`.

## Direct download

```
https://raw.githubusercontent.com/astis-io/releases/main/dist/<product>/v<version>/<product>-<version>-<os>-<arch>.<ext>
# e.g.
https://raw.githubusercontent.com/astis-io/releases/main/dist/astis-cli/v0.7.0/astis-cli-0.7.0-darwin-arm64.tar.gz
# checksum next to it:
https://raw.githubusercontent.com/astis-io/releases/main/dist/astis-cli/v0.7.0/astis-cli-0.7.0-darwin-arm64.tar.gz.sha256
```

## Latest version (for docs / scripts)

```
https://raw.githubusercontent.com/astis-io/releases/main/manifests/<product>/latest.json
```

## Artifact naming convention

```
<product>-<version>-<os>-<arch>.<ext>
```
- `os`: `linux` | `darwin` | `windows`
- `arch`: `amd64` (x86_64) | `arm64` (aarch64)
- `ext`: `tar.gz` (Unix) | `zip` (Windows)

Names are **immutable** once documentation links to them.

## Questions

### How do I verify an ASTIS download?

Hash the file locally and check the detached PGP signature over that SHA-256 digest
against the release signing key pinned in this repository (`astis-signing.asc`), or run
`./verify.sh <file>`. ASTIS signs the SHA-256 digest of each artifact, never the file
itself: the signing service receives only the digest. This is the same hash-only signing
that [ASTIS Sign & Verify](https://astis.io/signing) offers; anyone can check the result
with `gpg`, without an ASTIS account. Step by step: [VERIFYING.md](VERIFYING.md).

### Which clients read `ASTIS:v3`, and which need `ASTIS:v2`?

astis-cli 0.7.0 writes `ASTIS:v3` by default. A v3 envelope is bound to the cluster,
namespace and service account, so the key service opens it only for that workload.

| Client | Reads |
|---|---|
| astis-exec 0.4.0 and later | `ASTIS:v3` and `ASTIS:v2` |
| Go SDK | `ASTIS:v3` and `ASTIS:v2` |
| Python, Node.js and Java SDKs; Spring Boot starter | `ASTIS:v2` only |
| astis-exec 0.2.0 | `ASTIS:v2` only; see [Security notes](#security-notes-for-earlier-versions) |

For a client that reads only `ASTIS:v2`, seal with
`astis-cli encrypt --envelope-format v2`.

astis-exec 0.4.0 also presents a pod-bound token (TokenRequest) as the pod proof, which an
organization on ASTIS HYOK CVS checks. For that, the pod's service account needs RBAC
permission to request a token for itself (`create` on `serviceaccounts/token`). Without
it, the default mode falls back to the projected service-account token, the one 0.2.0
always sends, and an organization that requires the pod proof refuses it. astis-exec
0.4.0 refuses an envelope format it does not know before starting the application, and
logs nothing derived from a secret. Its source is in
[astis-io/astis-sdk](https://github.com/astis-io/astis-sdk/tree/main/sdks/go/cmd/astis-exec).
`manifests/astis-exec/latest.json` always names the current build.

### Where is the source?

The source of astis-exec and of the Workload Secrets SDKs is open (Apache-2.0) in
[astis-io/astis-sdk](https://github.com/astis-io/astis-sdk); deployable Kubernetes examples
are in [astis-io/astis-kubernetes](https://github.com/astis-io/astis-kubernetes). The
binaries in this repository are covered by [LICENSE](LICENSE).

## Verifying & auditing

- **End users:** verify any download yourself with [VERIFYING.md](VERIFYING.md)
  (a PGP signature over each file's SHA-256 digest; ASTIS signs the digest, never
  the file).
- **Maintainers / CI:** run [`scripts/release-audit.sh`](scripts/release-audit.sh)
  from the repo root before and after publishing. It re-checks every `.sha256`,
  verifies every `.asc` (a signature over the file's SHA-256 digest) against the
  pinned release signing key `1F1101A1778EEDFECF22C9A7B4615113F3C05CDB`, validates
  `dist/SIGNATURES.json`, syntax-checks the installers, and checks that no
  installer's minimum version is above its manifest and that every manifest asset is
  in `dist/` under its conventional name, with the SHA-256 the manifest gives. Add
  `RAW_SMOKE=1` after publishing to also probe the live `raw.githubusercontent.com`
  URLs.

  ```sh
  ./scripts/release-audit.sh
  ```
