#!/usr/bin/env bash
# One-time rebrand of imported OneOS content into PentWatch.
# Works on the devices/ layout of the PentWatch-ROM repository.
#
# Usage: rebrand-rom.sh <path to PentWatch-ROM repo> [brand name]

set -euo pipefail

ROM="${1:?usage: rebrand-rom.sh <rom repo> [brand]}"
BRAND="${2:-PentWatch}"
[ -d "$ROM/devices" ] || { echo "no devices/ folder in $ROM" >&2; exit 1; }

# Settings > System > About label ("OneOS Version" -> "PentWatch Version").
find "$ROM/devices" -path '*/patches/*' -name '*.xml.part' -print0 \
  | xargs -0 -r sed -i "s/OneOS Version/$BRAND Version/g"

for dev in "$ROM"/devices/*/replace; do
  # OneOS telemetry and OneOS update server clients have no source code;
  # drop them so PentWatch never reports to or updates from OneOS.
  rm -rf "$dev/system/priv-app/OneOSSTATS" "$dev/system/priv-app/OTAUpdater"
  rm -f  "$dev/system/etc/permissions/oneos.romstats.xml"

  perms="$dev/system/etc/permissions/privapp-permissions-oneteam.xml"
  if [ -f "$perms" ]; then
    sed -i -e '/wear.updater.oneos.otaupdater/,/<\/privapp-permissions>/d' \
           -e '/package="oneos.romstats"/,/<\/privapp-permissions>/d' \
           -e "s/ONE Team/$BRAND Team/" "$perms"
    mv "$perms" "${perms%oneteam.xml}pentwatch.xml"
  fi
done

echo "Rebranded. Still manual: bootanimation.zip, OneOSCenter/ButtonLauncher APKs"
echo "(rebuild them with new package names and update privapp-permissions-pentwatch.xml)."
