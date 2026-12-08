#!/usr/bin/env bash
# Download stock partition images for one device into <dest>.
#
# Usage: fetch-stock.sh <url> <dest dir>
#
# <url> can be:
#   - a Google Drive file link (shared as "anyone with the link")
#   - any direct http(s) download link
# The download can be a single image, a .gz image, or an archive
# (.zip, .tar, .tar.gz, .tgz, .7z) holding the images anywhere inside.
#
# Accepted image names (TWRP backup names are renamed automatically):
#   system.img  | system_image.emmc.win
#   vendor.img  | vendor_image.emmc.win
#   boot.img    | boot.emmc.win

set -euo pipefail

URL="${1:?url}"
DEST="${2:?destination dir}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$DEST" "$TMP/dl" "$TMP/x"

if [[ "$URL" == *drive.google.com* || "$URL" == *docs.google.com* ]]; then
  echo "Downloading from Google Drive"
  # A venv avoids the "externally managed environment" pip error on Ubuntu 24.04.
  python3 -m venv "$TMP/venv"
  "$TMP/venv/bin/pip" install --quiet "gdown>=5"
  "$TMP/venv/bin/gdown" -O "$TMP/dl/stock" "$URL"
else
  echo "Downloading from URL"
  curl -fsSL --retry 3 -o "$TMP/dl/stock" "$URL"
fi

FILE="$TMP/dl/stock"
case "$(file -b "$FILE")" in
  Zip*)            unzip -q "$FILE" -d "$TMP/x" ;;
  7-zip*)          7z x -y -o"$TMP/x" "$FILE" >/dev/null ;;
  POSIX\ tar*)     tar xf "$FILE" -C "$TMP/x" ;;
  gzip*)
    # Either a .tar.gz or a single gzip-compressed image.
    if tar tzf "$FILE" >/dev/null 2>&1; then
      tar xzf "$FILE" -C "$TMP/x"
    else
      gunzip -c "$FILE" > "$TMP/x/system.img"
    fi
    ;;
  *)               mv "$FILE" "$TMP/x/system.img" ;;
esac

# Unpack any .gz images that were inside the archive.
find "$TMP/x" -type f -name '*.gz' -exec gunzip -f {} \;

pick() {
  # $1 = output name, rest = accepted names, first match wins
  local out="$1"; shift
  local name found
  for name in "$@"; do
    found="$(find "$TMP/x" -type f -name "$name" -print -quit)"
    if [ -n "$found" ]; then
      mv "$found" "$DEST/$out"
      echo "  $out <- ${found#"$TMP/x/"}"
      return 0
    fi
  done
  return 1
}

pick system.img system.img system_image.emmc.win || { echo "no system image found in download" >&2; exit 1; }
pick vendor.img vendor.img vendor_image.emmc.win || { echo "no vendor image found in download" >&2; exit 1; }
pick boot.img   boot.img boot.emmc.win || echo "  (no boot image, fine unless INCLUDE_BOOT=1)"
ls -lh "$DEST"
