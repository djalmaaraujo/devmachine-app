#!/bin/bash
# Downloads the zmx releases the app embeds and builds a universal binary of
# each from the two per-architecture ones upstream ships. The versions are
# pinned on purpose: zmx has a frozen IPC wire shape, and a client of one
# version cannot reach a session started by another, so a bump is a
# deliberate change, never a refresh.
#
# Two versions ship. ZMX_VERSION starts every new session. LEGACY_VERSION is
# the one before it, kept only to reach the sessions it started, which stay
# open across an app update; drop it once no released app has started a
# session with it for a while.
set -euo pipefail
cd "$(dirname "$0")/.."

ZMX_VERSION="1.0.2"
SHA_AARCH64="340732b4c4251162487e7865af05b29c45b5ebb667647452916f37253c5e6565"
SHA_X86_64="9c892d925f02de960ad29e81a8cd1d0ecab68d81178b7179bf8e8648cac12199"

LEGACY_VERSION="0.8.1"
LEGACY_SHA_AARCH64="1d86b1c9fba47fa707a6f0e976b20510b07c1c26d0ed010b9414b2a2c5e6beef"
LEGACY_SHA_X86_64="3208578ad91d8a62077772dc8a1369a92033d9e84169bac673ef8542b6ff9707"

OUT="vendor/zmx"
STAMP="$OUT/.version"
WANT="$ZMX_VERSION+$LEGACY_VERSION"

if [ -f "$OUT/zmx" ] && [ -f "$OUT/zmx-legacy" ] && [ "$(cat "$STAMP" 2>/dev/null || true)" = "$WANT" ]; then
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fetch() {
  local version="$1" arch="$2" want="$3"
  local file="zmx-$version-macos-$arch.tar.gz"
  curl -fsSL -o "$WORK/$file" \
    "https://github.com/neurosnap/zmx/releases/download/v$version/$file"
  local got=""
  got="$(shasum -a 256 "$WORK/$file" | cut -d' ' -f1)"
  if [ "$got" != "$want" ]; then
    echo "FAILED: $file checksum $got, expected $want" >&2
    exit 1
  fi
  mkdir -p "$WORK/$version/$arch"
  tar -xzf "$WORK/$file" -C "$WORK/$version/$arch"
}

universal() {
  local version="$1" out="$2"
  lipo -create "$WORK/$version/aarch64/zmx" "$WORK/$version/x86_64/zmx" -output "$out"
  chmod 755 "$out"
  echo "zmx $version: $out ($(lipo -archs "$out"))"
}

fetch "$ZMX_VERSION" aarch64 "$SHA_AARCH64"
fetch "$ZMX_VERSION" x86_64 "$SHA_X86_64"
fetch "$LEGACY_VERSION" aarch64 "$LEGACY_SHA_AARCH64"
fetch "$LEGACY_VERSION" x86_64 "$LEGACY_SHA_X86_64"

mkdir -p "$OUT"
universal "$ZMX_VERSION" "$OUT/zmx"
universal "$LEGACY_VERSION" "$OUT/zmx-legacy"
echo "$WANT" > "$STAMP"
