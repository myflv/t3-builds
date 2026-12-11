# t3-builds

Unofficial builds of [T3 Code](https://github.com/pingdotgg/t3code) with the per-file attachment
limit raised from **50 MiB to 1 GiB** (server, web client, and Android client).

Only two artifacts are produced:

| Artifact | Purpose |
| --- | --- |
| `t3-<version>-linux-x64.tar.gz` | t3 server / CLI, same layout as the official archive |
| `T3-Code-<version>-android-arm64.apk` | Android client (arm64) |

Not affiliated with T3 Code. T3 Code's source is MIT licensed; its name and branding are not.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/myflv/t3-builds/main/scripts/install.sh | bash
```

Or pin a version:

```bash
curl -fsSL https://raw.githubusercontent.com/myflv/t3-builds/main/scripts/install.sh | bash -s -- --version 0.1.15
```

The script downloads the archive and `SHA256SUMS`, verifies the checksum, extracts it to
`~/.t3/runtime/versions/<version>` (the layout `install.sh` from T3 Code uses), and writes a
`~/.local/bin/t3` launcher.

If the repository is private, export a token before installing:

```bash
export T3_BUILDS_TOKEN=ghp_...
```

Run the server with:

```bash
t3 up
```

## Staying patched during updates

The launcher exports:

```bash
T3CODE_RELEASE_BASE_URL=https://github.com/myflv/t3-builds/releases/download
```

T3's server self-update uses that base URL, so when a client asks the server to update to a
version this repository has built, it downloads the patched archive instead of the official one.
Versions that have not been built fail to update rather than silently reverting to 50 MiB.

If you start `t3` without the launcher (for example from a systemd unit), set
`T3CODE_RELEASE_BASE_URL` in that environment yourself.

## Builds

`.github/workflows/release.yml`:

- Runs daily at 04:00 UTC and on manual dispatch.
- Resolves the newest **stable** upstream release (or the `version` input).
- Skips versions that already have a release here, unless `force` is set.
- Clones `pingdotgg/t3code` at that tag, applies `patches/attachment-limit.mjs`, typechecks, runs
  the two affected test files, and builds the server archive and the Android APK.
- Verifies the artifacts contain the 1 GiB limit before publishing.
- Publishes a GitHub release `v<version>` with both assets and `SHA256SUMS`.

Manual run:

```bash
gh workflow run release.yml -f version=0.1.15
gh workflow run release.yml -f version=0.1.15 -f force=true   # rebuild
```

No repository secrets are needed: the workflow uses the built-in `GITHUB_TOKEN` with
`contents: write`.

## The patch

`patches/attachment-limit.mjs` changes:

- `packages/contracts/src/chatAttachment.ts` — the shared limit constant.
- `apps/server/src/orchestration-v2/ThreadManagementService.ts` — keeps the transcript export cap
  at 50 MiB with its own constant.
- Both affected server tests and `docs/user/composer.md`.

Every replacement is asserted. When upstream reorganizes these files the workflow fails in the
patch step instead of producing a build without the change; update the script then.

## Caveats

- The Android APK is signed with the standard debug key. Uninstall the Play Store build (or use a
  signature-bypass tool) before installing; Play Store updates will not apply.
- Only `linux-x64` and Android `arm64-v8a` are built. No macOS, Windows, iOS, or Linux arm64.
- The APK is built with `T3CODE_MOBILE_UPDATES_ENABLED=0`, so OTA cannot replace the patched JS.
- Providers still enforce their own limits; raising the upload cap does not make a provider accept
  a file it rejects.
