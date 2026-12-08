#!/usr/bin/env bash
# Download a custom kernel and put it where build.sh looks for it.
#
# Usage: fetch-kernel.sh <source> <dest kernel dir>
#
# <source> is either:
#   - owner/repo : the newest release (pre-releases included) of that GitHub
#                  repository; its AnyKernel3 zip (or any .zip) is used
#   - a direct http(s) URL to an AnyKernel3 zip or a bare kernel image
# Needs GH_TOKEN for owner/repo sources (the workflow token is enough for
# public repositories).

set -euo pipefail

SRC="${1:?source}"
DEST="${2:?destination dir}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$DEST"

if [[ "$SRC" == http://* || "$SRC" == https://* ]]; then
  echo "Downloading kernel from URL"
  curl -fsSL --retry 3 -o "$TMP/kernel.dl" "$SRC"
else
  tag="$(gh api "repos/$SRC/releases?per_page=1" --jq '.[0].tag_name')"
  [ -n "$tag" ] && [ "$tag" != null ] || { echo "no releases in $SRC" >&2; exit 1; }
  asset="$(gh api "repos/$SRC/releases/tags/$tag" \
    --jq '[.assets[].name | select(endswith(".zip"))] | (map(select(startswith("AnyKernel"))) + .) | .[0]')"
  [ -n "$asset" ] && [ "$asset" != null ] || { echo "no .zip asset in $SRC@$tag" >&2; exit 1; }
  echo "Downloading $asset from $SRC@$tag"
  gh release download "$tag" -R "$SRC" -p "$asset" -O "$TMP/kernel.dl"
fi

if unzip -l "$TMP/kernel.dl" >/dev/null 2>&1; then
  # AnyKernel3 zip: the kernel image sits at the top level.
  for name in zImage-dtb Image.gz-dtb Image.gz zImage Image; do
    if unzip -l "$TMP/kernel.dl" "$name" >/dev/null 2>&1; then
      unzip -p "$TMP/kernel.dl" "$name" > "$DEST/$name"
      echo "Kernel: $name ($(du -h "$DEST/$name" | cut -f1))"
      exit 0
    fi
  done
  echo "no kernel image found in the zip" >&2
  exit 1
fi

# Not a zip: treat the download as a bare zImage-dtb.
mv "$TMP/kernel.dl" "$DEST/zImage-dtb"
echo "Kernel: zImage-dtb ($(du -h "$DEST/zImage-dtb" | cut -f1))"
