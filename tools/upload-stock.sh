#!/usr/bin/env bash
# Upload stock partition dumps as release assets, once per device.
# The build workflow downloads them from the "stock-<device>" release.
#
# Usage: tools/upload-stock.sh <device> <dir with system.img vendor.img [boot.img]>
# Run inside your PentWatch-ROM clone with gh logged in. Keep the repo private:
# these images contain proprietary Mobvoi and Google software.

set -euo pipefail
DEVICE="${1:?device}"
DIR="${2:?directory with the images}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

files=()
for img in system vendor boot; do
  [ -f "$DIR/$img.img" ] || continue
  echo "Compressing $img.img"
  gzip -c -6 "$DIR/$img.img" > "$TMP/$img.img.gz"
  size=$(stat -c %s "$TMP/$img.img.gz")
  # GitHub release assets must stay under 2 GiB.
  [ "$size" -lt 2147483648 ] || { echo "$img.img.gz is over 2 GiB" >&2; exit 1; }
  files+=("$TMP/$img.img.gz")
done

gh release view "stock-$DEVICE" >/dev/null 2>&1 \
  || gh release create "stock-$DEVICE" --prerelease --title "Stock images ($DEVICE)" \
       --notes "Stock partition dumps used as the build base. Do not publish."
gh release upload "stock-$DEVICE" "${files[@]}" --clobber
echo "Uploaded: ${files[*]##*/}"
