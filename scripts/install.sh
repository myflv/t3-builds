#!/usr/bin/env bash
# Installs patched t3 builds from myflv/t3-builds.
set -euo pipefail

REPO="${T3_BUILDS_REPO:-myflv/t3-builds}"
BASE_URL="${T3_BUILDS_BASE_URL:-https://github.com/${REPO}/releases/download}"
T3_HOME="${T3CODE_HOME:-$HOME/.t3}"
BIN_DIR="${T3CODE_INSTALL_BIN_DIR:-$HOME/.local/bin}"
VERSION="${T3_VERSION:-}"

usage() {
  cat <<'EOF'
Usage: install.sh [--version <x.y.z>]

Respects T3CODE_HOME, T3CODE_INSTALL_BIN_DIR, and T3_BUILDS_TOKEN.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="${2:?missing value for --version}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

for cmd in curl tar sha256sum; do
  command -v "$cmd" >/dev/null || { echo "${cmd} is required" >&2; exit 1; }
done

case "$(uname -m)" in
  x86_64|amd64) ;;
  *) echo "Only linux-x64 builds are published (found $(uname -m))." >&2; exit 1 ;;
esac

if [ -n "${T3_BUILDS_TOKEN:-}" ]; then
  fetch() { curl -fsSL -H "Authorization: Bearer ${T3_BUILDS_TOKEN}" "$@"; }
else
  fetch() { curl -fsSL "$@"; }
fi

if [ -z "$VERSION" ]; then
  VERSION="$(fetch "https://api.github.com/repos/${REPO}/releases/latest" |
    sed -n 's/.*"tag_name": *"v\([0-9][0-9.]*\)".*/\1/p' | head -n 1)"
  if [ -z "$VERSION" ]; then
    echo "Could not resolve the latest release from ${REPO}; pass --version." >&2
    exit 1
  fi
fi

printf '%s\n' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' ||
  { echo "Invalid version: ${VERSION}" >&2; exit 1; }

archive="t3-${VERSION}-linux-x64.tar.gz"
versions_dir="${T3_HOME}/runtime/versions"
target_dir="${versions_dir}/${VERSION}"

mkdir -p "$versions_dir"
staging="$(mktemp -d "${versions_dir}/.staging-XXXXXX")"
trap 'rm -rf "$staging"' EXIT

echo "Installing t3 ${VERSION} from ${REPO}..."
fetch "${BASE_URL}/v${VERSION}/${archive}" -o "${staging}/${archive}"
fetch "${BASE_URL}/v${VERSION}/SHA256SUMS" -o "${staging}/SHA256SUMS"

expected="$(awk -v f="$archive" '{ n = $2; sub(/^\*/, "", n) } n == f { print $1 }' "${staging}/SHA256SUMS")"
[ -n "$expected" ] || { echo "SHA256SUMS has no entry for ${archive}." >&2; exit 1; }
actual="$(sha256sum "${staging}/${archive}" | cut -d' ' -f1)"
[ "$expected" = "$actual" ] || { echo "Checksum mismatch for ${archive}." >&2; exit 1; }

tar -xzf "${staging}/${archive}" -C "$staging" --strip-components=1
rm -f "${staging}/${archive}" "${staging}/SHA256SUMS"
"${staging}/t3" --version

rm -rf "$target_dir"
mv "$staging" "$target_dir"
trap - EXIT

mkdir -p "$BIN_DIR"
launcher="${BIN_DIR}/t3"
if [ -e "$launcher" ] && ! grep -q "T3 builds launcher" "$launcher" 2>/dev/null; then
  mv "$launcher" "${launcher}.bak.$(date +%Y%m%d%H%M%S)"
fi
cat >"$launcher" <<EOF
#!/bin/sh
# T3 builds launcher: self-updates download patched releases from this repo.
export T3CODE_RELEASE_BASE_URL="${BASE_URL}"
exec "${target_dir}/t3" "\$@"
EOF
chmod +x "$launcher"

echo "Installed t3 ${VERSION} at ${target_dir}"
echo "Run: ${launcher} up"
