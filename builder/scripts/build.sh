#!/usr/bin/env bash
# PentWatch ROM builder.
#
# Builds a flashable ROM from stock images with free Linux tools:
#   1. take the stock system/vendor/boot images of the watch
#   2. delete unwanted stock apps (config/deletefiles.txt)
#   3. copy devices/<device>/replace over system and vendor
#   4. apply strings.xml.part patches to APKs (e.g. ClockworkSettings)
#   5. copy the PentWatch overlay (your own branding and apps)
#   6. build boot.img with your custom kernel, if there is one
#   7. pack everything into a TWRP-flashable zip
#
# Usage: build.sh <rover|rubyfish>
#
# Expected layout under $WORK (default /work, the Docker volume):
#   stock/<device>/system.img   raw or sparse dump of the system partition
#   stock/<device>/vendor.img   raw or sparse dump of the vendor partition
#   stock/<device>/boot.img     needed for a custom kernel, or with INCLUDE_BOOT=1
#   rom/                        the PentWatch-ROM repository (devices/, config/)
#     devices/<device>/kernel/    custom kernel (zImage-dtb, Image.gz-dtb, ...),
#                                 repacked into the stock boot.img ramdisk
#     devices/<device>/boot/boot.img  complete custom boot image, used as-is
#   overlay/<device>/system/... optional PentWatch files, applied last
#   overlay/<device>/vendor/... optional PentWatch files, applied last
#   out/                        build results
#
# Environment knobs:
#   ROM_NAME        zip name prefix                    (default PentWatch)
#   ROM_VERSION     value for ro.pentwatch.version     (default: date)
#   INCLUDE_BOOT    1 to flash the stock boot.img too  (default 0;
#                   a custom kernel or boot.img is always flashed)
#   SKIP_DELETE     1 to keep the stock apps           (default 0)
#   SKIP_PATCHES    1 to skip APK resource patches     (default 0)
#   KEEP_WORKDIR    1 to keep the temp directory       (default 0)
#   APKTOOL         apktool command                    (default apktool, needs 2.9+)
#   STRICT_PATCHES  1 to stop when an APK patch fails  (default 0: warn, keep stock APK)
#   DEVICE_SDK      minSdk used to rebuild resources   (default 28, Android 9)

set -Eeuo pipefail

DEVICE="${1:-}"
WORK="${WORK:-/work}"
ROM_NAME="${ROM_NAME:-PentWatch}"
ROM_VERSION="${ROM_VERSION:-$(date +%Y%m%d)}"
INCLUDE_BOOT="${INCLUDE_BOOT:-0}"
SKIP_DELETE="${SKIP_DELETE:-0}"
SKIP_PATCHES="${SKIP_PATCHES:-0}"
KEEP_WORKDIR="${KEEP_WORKDIR:-0}"
# apktool 2.9+ is required: older versions cannot rebuild apps that contain
# inline "$" resources (ClockworkSettings does). Distro packages are too old.
APKTOOL="${APKTOOL:-apktool}"
STRICT_PATCHES="${STRICT_PATCHES:-0}"
DEVICE_SDK="${DEVICE_SDK:-28}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
FLASH_DIR="${FLASH_DIR:-$SCRIPT_DIR/../flash}"

log()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

case "$DEVICE" in
  rover|rubyfish) ;;
  *) die "usage: $0 <rover|rubyfish>" ;;
esac
[ "$(id -u)" -eq 0 ] || die "must run as root (loop mounts); in Docker use --privileged"

STOCK="$WORK/stock/$DEVICE"
ROM="$WORK/rom"
OVERLAY="$WORK/overlay/$DEVICE"
OUT="$WORK/out"
REPLACE="$ROM/devices/$DEVICE/replace"
PATCHES="$ROM/devices/$DEVICE/patches"
DELETE_LIST="$ROM/config/deletefiles.txt"
KERNEL_DIR="$ROM/devices/$DEVICE/kernel"
CUSTOM_BOOT="$ROM/devices/$DEVICE/boot/boot.img"

[ -f "$STOCK/system.img" ] || die "missing $STOCK/system.img"
[ -f "$STOCK/vendor.img" ] || die "missing $STOCK/vendor.img"
[ -d "$REPLACE" ] || die "missing replace tree: $REPLACE"

# Files still stored as Git LFS pointers would be flashed as 130-byte text files.
lfs_pointers="$(grep -rl --include='*.apk' '^version https://git-lfs' "$ROM/devices" 2>/dev/null || true)"
[ -z "$lfs_pointers" ] || die "APKs are Git LFS pointers, run 'git lfs pull' in $ROM first"

TMP="$(mktemp -d /tmp/pentwatch.XXXXXX)"
MNT_SYS="$TMP/mnt/system"
MNT_VEN="$TMP/mnt/vendor"
mkdir -p "$MNT_SYS" "$MNT_VEN" "$OUT"

cleanup() {
  set +e
  mountpoint -q "$MNT_SYS" && umount "$MNT_SYS"
  mountpoint -q "$MNT_VEN" && umount "$MNT_VEN"
  [ "$KEEP_WORKDIR" = 1 ] || rm -rf "$TMP"
}
trap cleanup EXIT

# --- 1. Prepare images ----------------------------------------------------

# Copy an image into the work dir, unsparsing it when needed.
prepare_image() {
  local src="$1" dst="$2" magic
  magic="$(od -An -tx4 -N4 "$src" | tr -d ' ')"
  if [ "$magic" = "ed26ff3a" ]; then
    log "Unsparsing $(basename "$src")"
    simg2img "$src" "$dst"
  else
    cp --sparse=always "$src" "$dst"
  fi
  e2fsck -fy "$dst" >/dev/null 2>&1 || [ $? -le 2 ] || die "e2fsck failed on $dst"
}

log "Preparing images for $DEVICE"
prepare_image "$STOCK/system.img" "$TMP/system.img"
prepare_image "$STOCK/vendor.img" "$TMP/vendor.img"

mount -o loop,rw "$TMP/system.img" "$MNT_SYS"
mount -o loop,rw "$TMP/vendor.img" "$MNT_VEN"

# Android 9 on these watches is system-as-root: the image holds / with /system inside.
if [ -f "$MNT_SYS/system/build.prop" ]; then
  SYS_ROOT="$MNT_SYS/system"
elif [ -f "$MNT_SYS/build.prop" ]; then
  SYS_ROOT="$MNT_SYS"
else
  die "no build.prop found in system image, is it the right partition?"
fi
VEN_ROOT="$MNT_VEN"

# Map a "system/..." or "vendor/..." path to its location in the mounted images.
resolve_path() {
  case "$1" in
    system/*) printf '%s/%s' "$SYS_ROOT" "${1#system/}" ;;
    vendor/*) printf '%s/%s' "$VEN_ROOT" "${1#vendor/}" ;;
    *) return 1 ;;
  esac
}

# --- SELinux label helpers --------------------------------------------------

get_label() {
  getfattr -h --only-values -n security.selinux "$1" 2>/dev/null | tr -d '\0' || true
}

set_label() {
  [ -n "$2" ] && setfattr -h -n security.selinux -v "$2" "$1"
}

# New files inherit the label of their parent directory, which matches the
# stock file_contexts for app, priv-app, lib, etc and media on these builds.
label_like_parent() {
  local parent label
  parent="$(dirname "$1")"
  label="$(get_label "$parent")"
  [ -n "$label" ] || return 0
  set_label "$1" "$label"
}

# Create missing directories one level at a time, with Android defaults.
make_dirs() {
  local dir="$1"
  [ -d "$dir" ] && return 0
  make_dirs "$(dirname "$dir")"
  mkdir "$dir"
  chown 0:0 "$dir"
  chmod 0755 "$dir"
  label_like_parent "$dir"
}

# Install one file, keeping owner/mode/label when it replaces a stock file.
install_file() {
  local src="$1" dst="$2"
  make_dirs "$(dirname "$dst")"
  if [ -f "$dst" ]; then
    # Writing in place keeps the inode, so ownership and xattrs survive.
    cat "$src" > "$dst"
  else
    cp "$src" "$dst"
    chown 0:0 "$dst"
    chmod 0644 "$dst"
    label_like_parent "$dst"
  fi
}

# Copy a whole <system|vendor> tree into the images.
apply_tree() {
  local base="$1" rel dst
  [ -d "$base" ] || return 0
  while IFS= read -r -d '' file; do
    rel="${file#"$base"/}"
    dst="$(resolve_path "$rel")" || { warn "skipping $rel (not under system/ or vendor/)"; continue; }
    install_file "$file" "$dst"
  done < <(find "$base" -type f -print0)
}

# --- 2. Delete stock apps ---------------------------------------------------

if [ "$SKIP_DELETE" != 1 ] && [ -f "$DELETE_LIST" ]; then
  log "Removing stock files listed in config/deletefiles.txt"
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"
    line="$(printf '%s' "$line" | tr -d '\r' | sed 's/[[:space:]]*$//')"
    [ -n "$line" ] || continue
    target="$(resolve_path "$line")" || continue
    if [ -e "$target" ]; then
      rm -rf "$target"
      echo "   removed $line"
    fi
  done < "$DELETE_LIST"
fi

# --- 3. Apply replace/ tree -------------------------------------------------

log "Applying replace tree ($REPLACE)"
apply_tree "$REPLACE"

# --- 4. Apply APK resource patches -----------------------------------------

# Rebuild the resources with apktool and put resources.arsc plus res/ back
# into the original APK, keeping its code, manifest and signature block.
# Android 9 does not fully verify APKs on the system partition at boot.
# res/ is swapped as a whole because the rebuilt table may use different
# file paths than the original (e.g. obfuscated or inline "$" resources).
patch_apk() {
  local patch_dir="$1" apk_name apk work decoded built
  apk_name="$(basename "$patch_dir")"
  apk="$(find "$SYS_ROOT" "$VEN_ROOT" -type f -name "$apk_name" -print -quit)"
  if [ -z "$apk" ]; then
    warn "patch target $apk_name not found, skipping"
    return 0
  fi
  log "Patching $apk_name"
  work="$TMP/patch/$apk_name"
  decoded="$work/decoded"
  built="$work/built.apk"
  mkdir -p "$work"

  # Every step returns on failure: set -e is not active when the caller
  # checks this function's status, and the stock APK must stay untouched.
  $APKTOOL d -f -s -o "$decoded" -p "$TMP/apktool-fw" "$apk" >/dev/null || return 1

  # Stock apps often declare an old minSdk while using newer resources
  # (e.g. adaptive icons in mipmap-anydpi), which aapt2 rejects. The rebuilt
  # manifest is thrown away, so raise minSdk to the device level (Android 9).
  local min_sdk
  min_sdk="$(sed -nE "s/^[[:space:]]*minSdkVersion:[[:space:]]*'?([0-9]+)'?.*/\1/p" "$decoded/apktool.yml" | head -1)"
  if [ -z "$min_sdk" ] || [ "$min_sdk" -lt "$DEVICE_SDK" ]; then
    sed -i -E "s/^([[:space:]]*minSdkVersion:).*/\1 '$DEVICE_SDK'/" "$decoded/apktool.yml" || return 1
  fi

  while IFS= read -r -d '' part; do
    local rel="${part#"$patch_dir"/}"
    case "$rel" in
      *.xml.part)
        python3 "$SCRIPT_DIR/merge_strings.py" "$part" "$decoded/${rel%.part}" || return 1
        ;;
      *)
        # Any other file is a direct replacement (drawables, raw files...).
        mkdir -p "$(dirname "$decoded/$rel")" && cp "$part" "$decoded/$rel" || return 1
        ;;
    esac
  done < <(find "$patch_dir" -type f -print0)

  $APKTOOL b -o "$built" -p "$TMP/apktool-fw" "$decoded" >/dev/null || return 1

  # Swap resources.arsc (stored uncompressed) and res/ into a copy of the original APK.
  mkdir -p "$work/res-new"
  unzip -o -q "$built" 'resources.arsc' 'res/*' -d "$work/res-new" || return 1
  cp "$apk" "$work/patched.apk" || return 1
  zip -q -d "$work/patched.apk" 'res/*' >/dev/null 2>&1 || true
  (cd "$work/res-new" && zip -q -0 "$work/patched.apk" resources.arsc && zip -q -r -D "$work/patched.apk" res) || return 1
  zipalign -f -p 4 "$work/patched.apk" "$work/aligned.apk" || return 1
  [ -s "$work/aligned.apk" ] || return 1
  # Only now overwrite the stock APK (in place, to keep owner and label).
  cat "$work/aligned.apk" > "$apk"
}

if [ "$SKIP_PATCHES" != 1 ] && [ -d "$PATCHES" ]; then
  log "Applying APK patches"
  # apktool needs the device framework to decode system apps.
  mkdir -p "$TMP/apktool-fw"
  for fw in "$SYS_ROOT"/framework/*.apk; do
    [ -f "$fw" ] || continue
    $APKTOOL if -p "$TMP/apktool-fw" "$fw" >/dev/null 2>&1 || warn "could not install framework $(basename "$fw")"
  done
  while IFS= read -r -d '' patch_dir; do
    # A failed patch is cosmetic: keep the stock APK and continue, unless
    # STRICT_PATCHES=1 asks to stop the build.
    if ! patch_apk "$patch_dir"; then
      [ "$STRICT_PATCHES" = 1 ] && die "patch $(basename "$patch_dir") failed"
      warn "patch $(basename "$patch_dir") failed, keeping the stock APK"
      if [ -n "${GITHUB_ACTIONS:-}" ]; then
        echo "::warning::APK patch $(basename "$patch_dir") failed, stock APK kept"
      fi
    fi
  done < <(find "$PATCHES" -mindepth 1 -maxdepth 1 -type d -name '*.apk' -print0)
fi

# --- 5. PentWatch overlay and build.prop branding ---------------------------

if [ -d "$OVERLAY" ]; then
  log "Applying PentWatch overlay ($OVERLAY)"
  apply_tree "$OVERLAY"
fi

log "Branding build.prop"
BUILD_PROP="$SYS_ROOT/build.prop"
sed -i '/^# PentWatch$/,$d' "$BUILD_PROP"
cat >> "$BUILD_PROP" <<EOF
# PentWatch
ro.pentwatch.version=$ROM_VERSION
ro.pentwatch.device=$DEVICE
EOF

DISPLAY_ID="$(grep -m1 '^ro.build.display.id=' "$BUILD_PROP" | cut -d= -f2- | tr ' /' '__')"
DISPLAY_ID="${DISPLAY_ID:-unknown}"

# --- Free space check -------------------------------------------------------

for m in "$MNT_SYS" "$MNT_VEN"; do
  avail="$(df -P "$m" | awk 'NR==2 {print $4}')"
  [ "$avail" -gt 0 ] || die "$(basename "$m") image is full, remove apps from replace/ or overlay/"
  echo "   $(basename "$m"): $((avail / 1024)) MB free"
done

sync
umount "$MNT_SYS"
umount "$MNT_VEN"
e2fsck -fy "$TMP/system.img" >/dev/null 2>&1 || [ $? -le 2 ] || die "system image is corrupted after patching"
e2fsck -fy "$TMP/vendor.img" >/dev/null 2>&1 || [ $? -le 2 ] || die "vendor image is corrupted after patching"

# --- 6. Boot image ------------------------------------------------------------

BOOT_IMG=""
KERNEL=""
for name in zImage-dtb Image.gz-dtb Image.gz zImage Image; do
  if [ -f "$KERNEL_DIR/$name" ]; then KERNEL="$KERNEL_DIR/$name"; break; fi
done

if [ -f "$CUSTOM_BOOT" ]; then
  log "Using custom boot image ($CUSTOM_BOOT)"
  BOOT_IMG="$CUSTOM_BOOT"
elif [ -n "$KERNEL" ]; then
  [ -f "$STOCK/boot.img" ] || die "custom kernel found but $STOCK/boot.img is missing"
  log "Repacking stock boot.img with custom kernel $(basename "$KERNEL")"
  # Read back the exact mkbootimg arguments of the stock image (header
  # version, offsets, cmdline, ramdisk) and swap only the kernel.
  mapfile -d '' stock_args < <(unpack_bootimg --boot_img "$STOCK/boot.img" \
    --out "$TMP/boot-unpacked" --format=mkbootimg -0)
  new_args=()
  for ((i = 0; i < ${#stock_args[@]}; i++)); do
    if [ "${stock_args[i]}" = "--kernel" ]; then
      new_args+=(--kernel "$KERNEL")
      i=$((i + 1))
    else
      new_args+=("${stock_args[i]}")
    fi
  done
  # pylib provides a stub "gki" module missing from some mkbootimg packages.
  PYTHONPATH="$SCRIPT_DIR/pylib${PYTHONPATH:+:$PYTHONPATH}" \
    mkbootimg "${new_args[@]}" --output "$TMP/boot.img"
  BOOT_IMG="$TMP/boot.img"
elif [ "$INCLUDE_BOOT" = 1 ]; then
  [ -f "$STOCK/boot.img" ] || die "INCLUDE_BOOT=1 but $STOCK/boot.img is missing"
  BOOT_IMG="$STOCK/boot.img"
fi

# --- 7. Pack flashable zip --------------------------------------------------

ZIP_NAME="${ROM_NAME}-${DISPLAY_ID}_${DEVICE}_${ROM_VERSION}.zip"
log "Packing $ZIP_NAME"
PKG="$TMP/pkg"
mkdir -p "$PKG/META-INF/com/google/android"
sed -e "s/@DEVICE@/$DEVICE/g" -e "s/@ROM_NAME@/$ROM_NAME $ROM_VERSION/g" \
  "$FLASH_DIR/update-binary" > "$PKG/META-INF/com/google/android/update-binary"
cp "$FLASH_DIR/updater-script" "$PKG/META-INF/com/google/android/updater-script"
mv "$TMP/system.img" "$TMP/vendor.img" "$PKG/"
[ -z "$BOOT_IMG" ] || cp "$BOOT_IMG" "$PKG/boot.img"

rm -f "$OUT/$ZIP_NAME"
(cd "$PKG" && zip -q -r -9 "$OUT/$ZIP_NAME" META-INF ./*.img)
(cd "$OUT" && sha256sum "$ZIP_NAME" > "$ZIP_NAME.sha256")

log "Done: $OUT/$ZIP_NAME ($(du -h "$OUT/$ZIP_NAME" | cut -f1))"
