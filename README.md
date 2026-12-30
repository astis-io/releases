# ASTIS Releases — signed binaries for ASTIS tools

ASTIS is a cryptographic trust layer: it protects your business data and proves it is
authentic — without storing it or reading it. This repository is the official download
index for the ASTIS command-line tools and daemon. Every artifact is checksummed and
signed, and you can verify it yourself without an ASTIS account — see
[VERIFYING.md](VERIFYING.md). Full documentation: <https://astis.io/docs>.
Licensing: [LICENSE](LICENSE).

| Tool | What it is for | Product page |
|---|---|---|
| **astis-cli** | Seals secrets on your machine for [ASTIS Workload Secrets](https://astis.io/workload-secrets); signs and checks Git commits, files and container images for [Sign & Verify](https://astis.io/signing) | <https://astis.io/workload-secrets>, <https://astis.io/signing> |
| **astis-exec** | Pod-side unsealer: decrypts sealed environment values in the pod's RAM, then runs your unmodified app | <https://astis.io/workload-secrets> |
| **astis-mcpd** | Self-hosted runtime of [ASTIS MCP](https://astis.io/mcp) for agent crypto operations in your own infrastructure | <https://astis.io/mcp> |

> Binaries live in **`dist/<product>/v<version>/`** and are served directly over
> `raw.githubusercontent.com` (the install scripts and docs download from there).
> The machine-readable source of truth for "what exists right now" is
> `manifests/<product>/latest.json`; it lists each asset's URL and SHA-256, but it
> is not signed. Each binary ships a `.sha256` and a detached PGP signature over its
> SHA-256 digest (`.asc`). `./verify.sh` accepts a file only if that signature is good
> and made by the release signing key `1F1101A1778EEDFECF22C9A7B4615113F3C05CDB`.

## What is new in astis-cli 0.8.0

Until now astis-cli did one job: it sealed secrets for Kubernetes. Version 0.8.0 also signs and checks what your team builds, from the commit to the container image.

| You want to | Command | API key |
|---|---|---|
| Seal a secret for a pod | `astis-cli encrypt` | `ASTIS_SEAL_API_KEY` |
| Sign Git commits and tags | `git commit -S`, `git tag -s` | `ASTIS_SIGN_API_KEY` |
| Check every commit of a range in CI | `astis-cli git-verify` | none |
| Sign a file | `astis-cli file-sign` | `ASTIS_FILE_API_KEY` |
| Check a signed file | `astis-cli file-verify` | none |
| Approve a base image or a third-party image | `astis-cli image-approve` | `ASTIS_APPROVE_API_KEY` |
| Sign a release of your container image | `astis-cli image-release` | `ASTIS_RELEASE_API_KEY` |
| Ask whether a release still holds | `astis-cli image-verify` | `ASTIS_VERIFY_API_KEY` |

Your commits, files and images stay with you. For a commit, a tag or a file, ASTIS receives its SHA-256. For an image release it receives the digests of the image and of its base images, the application name, the version and the commit ID. For an approval it receives the name, tag and digest of the image, the date and the reason.

Everything is signed with the signing keys of your organization. They stay in ASTIS, so there is no private key on a laptop or in a pipeline. What the laptop and the pipeline hold is an API key, which you can revoke in the portal.

### Sign Git commits and tags

Set it up once:

```sh
git config --global gpg.program astis-cli
git config --global commit.gpgsign true
git config --global astis.signer <fingerprint of your organization's Signing key>
astis-cli git-store-key
```

The fingerprint is in the portal, under Encryption keys. `git-store-key` puts your API key into the macOS Keychain or the Linux Secret Service. On Windows, set `ASTIS_SIGN_API_KEY` instead.

After that `git commit`, `git tag -s`, `git verify-commit` and `git log --show-signature` work as usual. In a pipeline, check a whole range:

```sh
export ASTIS_SIGNER=<fingerprint>
astis-cli git-verify v1.3.0..HEAD
```

The command exits with code 0 only if every commit in the range passes all required checks:

- each signature is valid and comes from your organization;
- the API key used to request it is allowed to sign commits, and is not a test key;
- if you provide a list of API keys and their owners (`astis.keys`), the commit author owns the key.

These checks look at the key that was used for signing. You don't need an API key to run them. The command needs the full history, and a CI checkout is usually shallow: set `fetch-depth: 0` in GitHub Actions or `GIT_DEPTH: 0` in GitLab CI. `astis-cli git-help` has ready examples for GitHub Actions and GitLab CI.

### Sign a file

```sh
export ASTIS_FILE_API_KEY="$(pass show astis/file-key | head -n 1)"
astis-cli file-sign app-1.4.0.tar.gz
```

It writes `app-1.4.0.tar.gz.asc`.

Whoever receives the file needs no ASTIS account:

```sh
astis-cli file-verify app-1.4.0.tar.gz --signer <fingerprint>
```

Plain `gpg` can check it too, once your certificate is imported:

```sh
openssl dgst -sha256 -binary app-1.4.0.tar.gz | gpg --verify app-1.4.0.tar.gz.asc -
```

The signature covers the content of the file. It does not cover its name.

### Sign a container image

First approve the base image, by its digest and until a date, at most 366 days ahead:

```sh
astis-cli image-approve docker.io/library/golang:1.26@sha256:<digest> \
  --for build --until 2027-06-30 --reason maker
```

Then, after the image is pushed, sign the release from a clean checkout:

```sh
export ASTIS_SIGNER=<fingerprint>
astis-cli image-release registry.example.com/shop/portal@sha256:<digest> \
  --app portal --since v1.3.0 --dockerfile Dockerfile
```

`image-release` signs nothing until all of this is true:

- every commit after `--since` has a good signature;
- the checkout has the full history and is exactly `HEAD`, with no untracked files that Git does not ignore;
- every base image in the Dockerfile is approved in ASTIS and named by its digest, not by a variable or a tag alone.

**On Windows,** Git changes line ends on checkout by default, and `image-release` refuses files that are not byte for byte those of the commit. Before you clone the repository, run `git config --global core.autocrlf false`.

The signatures go into the registry, beside the image, with your `docker login`. Kyverno finds them there. Each statement is signed twice, with ECDSA P-256 and with ML-DSA-65.

The CLI checks the Dockerfile and the Git history you provide. Those checks alone don't establish which inputs produced the image in the registry. `--also-built` compares the digest you supply with the digest of the image you are releasing. A match tells you the two values are equal. It doesn't establish who produced the second build or which base image either build used.

To ask later whether the release still holds:

```sh
astis-cli image-verify registry.example.com/shop/portal@sha256:<digest>
```

| State | What it means | Exit code 0 |
|---|---|---|
| `valid` | A valid release of your organization. If a recall is set for a later date, the command shows that date | yes |
| `approved` | The image is approved, and it is not a release of yours | only with `--approved-for build` or `--approved-for run`, if it was approved for that use |
| `recalled` | Somebody in your organization recalled it | no |
| `expired` | The approval has ended | no |
| `unknown` | ASTIS has not signed such a release for you, or cannot say so now | no |
| `key_revoked` | The key that signed it was revoked | no |
| `not_compared` | ASTIS has not yet compared this answer with its audit log | no |

The signature of a recalled release stays valid. To keep such a release out of your cluster, your admission policy has to ask ASTIS for the release status as well. A Kyverno policy can check that status when a pod is submitted for admission. Kubernetes enforces the decision. ASTIS does not manage the cluster or stop running pods.

### One API key for one job

An API key is a pass: with it a program asks ASTIS for a signature. The private key that signs stays in the key service and never reaches your pipeline. Each job reads its own variable, so one stolen key does not open everything. The server keeps some of these jobs apart: ASTIS refuses to issue one key that both signs releases and approves images. For commits and files, separate keys are a recommendation. **When you upgrade from 0.7.0:** `ASTIS_API_KEY` still works for sealing, and for nothing else. The new name for sealing is `ASTIS_SEAL_API_KEY`.

### Known limits

- The image commands work for organizations where release signing is switched on.
- `image-release` refuses a Dockerfile with a here-document (`<<`) or with `# syntax=` that has no digest, and names the line.
- GitHub and GitLab do not show "Verified" for these commits. Check them with `git-verify`.
- The Windows and macOS files are signed by ASTIS and not by Microsoft or Apple, so the system may warn about a file downloaded with a browser.
- There is no build for Windows on ARM.

## Products & platform coverage

Coverage fills in over time; a blank cell means "not built yet" (planned), not broken.

| Product | linux-amd64 | linux-arm64 | darwin-amd64 | darwin-arm64 | windows-amd64 |
|---|:--:|:--:|:--:|:--:|:--:|
| **astis-cli** (seal, sign, verify) | ✅ | ✅ | ✅ | ✅ | ✅ |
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
# astis-cli: seal, sign, verify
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
  `ASTIS:v2` (astis-exec 0.2.0; the Python, Node.js and Java SDKs and the Spring Boot
  starter before 0.2.0; see [which clients read which](#which-clients-read-astisv3-and-which-need-astisv2)),
  seal with `astis-cli encrypt --envelope-format v2`.

## Direct download

```
https://raw.githubusercontent.com/astis-io/releases/main/dist/<product>/v<version>/<product>-<version>-<os>-<arch>.<ext>
# e.g.
https://raw.githubusercontent.com/astis-io/releases/main/dist/astis-cli/v0.8.0/astis-cli-0.8.0-darwin-arm64.tar.gz
# checksum next to it:
https://raw.githubusercontent.com/astis-io/releases/main/dist/astis-cli/v0.8.0/astis-cli-0.8.0-darwin-arm64.tar.gz.sha256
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

astis-cli 0.7.0 and later write `ASTIS:v3` by default. A v3 envelope is bound to the cluster,
namespace and service account, so the key service opens it only for that workload.

| Client | Reads |
|---|---|
| astis-exec 0.4.0 and later | `ASTIS:v3` and `ASTIS:v2` |
| Go SDK | `ASTIS:v3` and `ASTIS:v2` |
| Python, Node.js and Java SDKs; Spring Boot starter — 0.2.0 and later | `ASTIS:v3` and `ASTIS:v2` |
| Python, Node.js and Java SDKs; Spring Boot starter — 0.1.x | `ASTIS:v2` only |
| astis-exec 0.2.0 | `ASTIS:v2` only; see [Security notes](#security-notes-for-earlier-versions) |

For a client that reads only `ASTIS:v2`, seal with
`astis-cli encrypt --envelope-format v2`.

astis-exec 0.4.0 and later also present a pod-bound token (TokenRequest) as the pod proof, which an
organization on ASTIS HYOK CVS checks. For that, the pod's service account needs RBAC
permission to request a token for itself (`create` on `serviceaccounts/token`). Without
it, the default mode falls back to the projected service-account token, the one 0.2.0
always sends, and an organization that requires the pod proof refuses it. They
refuse an envelope format they do not know before starting the application, and log
nothing derived from a secret. From 0.5.0, astis-exec waits up to 5 minutes, with the same
session keys, while ASTIS or your organization's key service does not answer. Its source is in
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
