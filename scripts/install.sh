#!/usr/bin/env bash
# Installs patched t3 builds from myflv/t3-builds into the layout the official install.sh uses.
set -euo pipefail

REPO="${T3_BUILDS_REPO:-myflv/t3-builds}"
BASE_URL="${T3_BUILDS_BASE_URL:-https://github.com/${REPO}/releases/download}"
T3_HOME="${T3CODE_HOME:-$HOME/.t3}"
BIN_DIR="${T3CODE_INSTALL_BIN_DIR:-$HOME/.local/bin}"
VERSION="${T3_VERSION:-}"
ASSUME_YES=0
NO_LAUNCHER=0

usage() {
  cat <<'EOF'
Usage: install.sh [options]

Options:
  --version <x.y.z>   Install a specific upstream release (default: latest)
  --home <dir>        t3 data directory (default: $T3CODE_HOME or ~/.t3)
  --bin-dir <dir>     Where to write the t3 launcher (default: ~/.local/bin)
  --yes               Replace an existing installation without asking
  --no-launcher       Do not write the t3 launcher
  -h, --help          Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="${2:?missing value for --version}"; shift 2 ;;
    --home) T3_HOME="${2:?missing value for --home}"; shift 2 ;;
    --bin-dir) BIN_DIR="${2:?missing value for --bin-dir}"; shift 2 ;;
    --yes) ASSUME_YES=1; shift ;;
    --no-launcher) NO_LAUNCHER=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

command -v curl >/dev/null 2>&1 || { echo "curl is required" >&2; exit 1; }
command -v tar >/dev/null 2>&1 || { echo "tar is required" >&2; exit 1; }

case "$(uname -m)" in
  x86_64|amd64) ;;
  *) echo "Only linux-x64 builds are published (found $(uname -m))." >&2; exit 1 ;;
esac

auth=()
if [ -n "${T3_BUILDS_TOKEN:-}" ]; then
  auth=(-H "Authorization: Bearer ${T3_BUILDS_TOKEN}")
fi

fetch() {
  curl -fsSL ${auth[@]+"${auth[@]}"} "$@"
}

if [ -z "$VERSION" ]; then
  VERSION="$(fetch "https://api.github.com/repos/${REPO}/releases/latest" |
    sed -n 's/.*"tag_name": *"v\([0-9][0-9.]*\)".*/\1/p' | head -n 1)"
  if [ -z "$VERSION" ]; then
    echo "Could not resolve the latest release from ${REPO}." >&2
    echo "Pass --version <x.y.z> or set T3_BUILDS_REPO." >&2
    exit 1
  fi
fi

if ! printf '%s\n' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  echo "Invalid version: ${VERSION}" >&2
  exit 1
fi

archive="t3-${VERSION}-linux-x64.tar.gz"
versions_dir="${T3_HOME}/runtime/versions"
target_dir="${versions_dir}/${VERSION}"

if [ -e "$target_dir" ] && [ "$ASSUME_YES" -ne 1 ]; then
  echo "t3 ${VERSION} is already installed at ${target_dir}."
  echo "Re-run with --yes to replace it (the old directory is kept as a .bak)."
  exit 1
fi

staging="$(mktemp -d "${TMPDIR:-/tmp}/t3-install-XXXXXX")"
trap 'rm -rf "$staging"' EXIT

echo "Downloading t3 ${VERSION} from ${REPO}..."
fetch "${BASE_URL}/v${VERSION}/${archive}" -o "${staging}/${archive}"
fetch "${BASE_URL}/v${VERSION}/SHA256SUMS" -o "${staging}/SHA256SUMS"

expected="$(awk -v file="$archive" '{ name = $2; sub(/^\.\//, "", name) } name == file { print $1 }' "${staging}/SHA256SUMS")"
if [ -z "$expected" ]; then
  echo "SHA256SUMS has no entry for ${archive}." >&2
  exit 1
fi
actual="$(sha256sum "${staging}/${archive}" | awk '{ print $1 }')"
if [ "$expected" != "$actual" ]; then
  echo "Checksum mismatch for ${archive}." >&2
  exit 1
fi

mkdir -p "$versions_dir"
if [ -e "$target_dir" ]; then
  backup="${target_dir}.bak.$(date +%Y%m%d%H%M%S)"
  echo "Backing up existing installation to ${backup}"
  mv "$target_dir" "$backup"
fi
mkdir -p "$target_dir"
tar -xzf "${staging}/${archive}" -C "$target_dir" --strip-components=1
ln -sfn "$target_dir" "${versions_dir}/current"

"${target_dir}/t3" --version

if [ "$NO_LAUNCHER" -ne 1 ]; then
  mkdir -p "$BIN_DIR"
  launcher="${BIN_DIR}/t3"
  if [ -e "$launcher" ] && ! grep -q "T3 builds launcher" "$launcher" 2>/dev/null; then
    mv "$launcher" "${launcher}.bak.$(date +%Y%m%d%H%M%S)"
  fi
  cat >"$launcher" <<EOF
#!/bin/sh
# T3 builds launcher: self-updates download patched releases from this repo.
export T3CODE_RELEASE_BASE_URL="${BASE_URL}"
exec "${versions_dir}/current/t3" "\$@"
EOF
  chmod +x "$launcher"
  echo "Launcher written to ${launcher}"
  case ":$PATH:" in
    *":${BIN_DIR}:"*) ;;
    *) echo "Add ${BIN_DIR} to PATH to run 't3'." ;;
  esac
fi

echo "Installed t3 ${VERSION} at ${target_dir}"
echo "Start it with: ${BIN_DIR}/t3 up"
