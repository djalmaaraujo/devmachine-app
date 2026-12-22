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
LEGACY_VERSION="0.8.1"
# Each archive's SHA-256, as upstream publishes it next to the archive.
SUMS="scripts/zmx.sha256"

OUT="vendor/zmx"
STAMP="$OUT/.version"
WANT="$ZMX_VERSION+$LEGACY_VERSION"

if [ -f "$OUT/zmx" ] && [ -f "$OUT/zmx-legacy" ] && [ "$(cat "$STAMP" 2>/dev/null || true)" = "$WANT" ]; then
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fetch() {
  local version="$1" arch="$2"
  local file="zmx-$version-macos-$arch.tar.gz"
  local want=""
  want="$(awk -v f="$file" '$2 == f { print $1 }' "$SUMS")"
  if [ -z "$want" ]; then
    echo "FAILED: no checksum for $file in $SUMS" >&2
    exit 1
  fi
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

fetch "$ZMX_VERSION" aarch64
fetch "$ZMX_VERSION" x86_64
fetch "$LEGACY_VERSION" aarch64
fetch "$LEGACY_VERSION" x86_64

mkdir -p "$OUT"
universal "$ZMX_VERSION" "$OUT/zmx"
universal "$LEGACY_VERSION" "$OUT/zmx-legacy"
echo "$WANT" > "$STAMP"
