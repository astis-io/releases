# ASTIS Releases

Official download index for ASTIS CLI &amp; daemon binaries. Full documentation:
**[astis.io/docs](https://astis.io/docs)**. Every artifact is checksummed and
signed — see [VERIFYING.md](VERIFYING.md). Licensing: [LICENSE](LICENSE).

> Binaries live in **`dist/<product>/v<version>/`** and are served directly over
> `raw.githubusercontent.com` (the install scripts and docs download from there).
> The machine-readable source of truth for "what exists right now" is
> `manifests/<product>/latest.json`. Each binary ships a `.sha256`; integrity is
> pinned in the manifest regardless of the (mutable) `main` URL.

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

Each installer detects your OS/arch, downloads the matching asset, and **fails
closed** — it verifies the sha256 and the PGP signature (pinned to the ASTIS
signing key) and refuses to install if either check fails or if `gpg`/`openssl`
are missing.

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

## Direct download

```
https://raw.githubusercontent.com/astis-io/releases/main/dist/<product>/v<version>/<product>-<version>-<os>-<arch>.<ext>
# e.g.
https://raw.githubusercontent.com/astis-io/releases/main/dist/astis-cli/v0.6.1/astis-cli-0.6.1-darwin-arm64.tar.gz
# checksum next to it:
https://raw.githubusercontent.com/astis-io/releases/main/dist/astis-cli/v0.6.1/astis-cli-0.6.1-darwin-arm64.tar.gz.sha256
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

## Verifying & auditing

- **End users:** verify any download yourself with [VERIFYING.md](VERIFYING.md)
  (hash-first PGP — ASTIS signs the SHA-256 digest, never your file).
- **Maintainers / CI:** run [`scripts/release-audit.sh`](scripts/release-audit.sh)
  from the repo root before and after publishing. It re-checks every `.sha256`,
  verifies every `.asc` against the pinned signing key
  `1F1101A1778EEDFECF22C9A7B4615113F3C05CDB`, validates `dist/SIGNATURES.json`,
  and syntax-checks the installers. Add `RAW_SMOKE=1` after publishing to also
  probe the live `raw.githubusercontent.com` URLs.

  ```sh
  ./scripts/release-audit.sh
  ```
