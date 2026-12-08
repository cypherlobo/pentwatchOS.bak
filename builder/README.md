# PentWatch builder

Builds a TWRP-flashable PentWatch ROM zip from the stock Mobvoi images,
using only free Linux tools.

Supported watches: `rover`, `rubyfish` (TicWatch Pro 3), `ricefish` (TicWatch E3).

## Pipeline

1. Unsparse and mount the stock `system.img` and `vendor.img`.
2. Delete stock files listed in `config/deletefiles.txt`.
3. Copy `devices/<device>/replace/` over the images.
   Replaced files keep their owner, mode and SELinux label. New files get
   `root:root`, `0644` (dirs `0755`) and the label of their parent directory.
4. Merge `devices/<device>/patches/<Name>.apk/**/strings.xml.part` into the
   matching APK with apktool. Only `resources.arsc` is swapped, so the original
   signature is kept.
5. Copy `overlay/<device>/` (your own PentWatch files) and stamp `build.prop`
   with `ro.pentwatch.version` and `ro.pentwatch.device`.
6. Pack `system.img`, `vendor.img` (and `boot.img` with `INCLUDE_BOOT=1`) into
   `out/PentWatch-<display.id>_<device>_<version>.zip` plus a `.sha256`.

## Volume layout

```
~/pentwatch/                 mounted as /work
├── stock/rover/system.img   dumped from the watch
├── stock/rover/vendor.img
├── stock/rover/boot.img     optional
├── rom/                     PentWatch-ROM repository (devices/, config/)
├── overlay/rover/system/... optional PentWatch files
└── out/                     results
```

## Usage

```bash
docker build -t pentwatch-builder .
docker run --rm --privileged -v ~/pentwatch:/work \
  -e ROM_VERSION=0.1 pentwatch-builder rover
```

`--privileged` is required for loop mounts. Without Docker, run
`sudo WORK=~/pentwatch scripts/build.sh rover` with the packages from the
Dockerfile installed.

Options (environment variables): `ROM_NAME`, `ROM_VERSION`, `INCLUDE_BOOT=1`,
`SKIP_DELETE=1`, `SKIP_PATCHES=1`, `KEEP_WORKDIR=1`.

## One-time rebrand

```bash
scripts/rebrand-rom.sh <PentWatch-ROM repo> PentWatch
```

Changes the Settings label to "PentWatch Version", removes the OneOS stats app
and OTA updater, and renames the privapp permissions file. The import workflow
runs it automatically.

## Flashing

Boot TWRP, copy the zip to the watch (`adb push` or `adb sideload`), install it,
then wipe data and cache when coming from stock or another ROM. The installer
refuses to flash on a different device model.
