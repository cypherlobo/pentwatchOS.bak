# PentWatch ROM

Wear OS custom ROM for the Mobvoi TicWatch Pro 3 (`rover` and `rubyfish`).
Everything builds on GitHub Actions.

## Layout

```
devices/<device>/replace/system/...   files copied over the stock system
devices/<device>/replace/vendor/...   files copied over the stock vendor
devices/<device>/patches/<App>.apk/   strings.xml.part overrides for stock apps
config/deletefiles.txt                stock files removed before building
overlay/<device>/system/...           your own files, copied last
devices/<device>/kernel/zImage-dtb    your custom kernel (repacked into the stock boot.img)
devices/<device>/boot/boot.img        or a complete custom boot image, used as-is
builder/                              build pipeline (scripts, installer)
tools/                                stock image download/upload helpers
```

## First time

1. Actions -> "Import OneOS (run once)" -> Run workflow. Fills `devices/` and `config/`.
2. Settings -> Secrets and variables -> Actions -> New repository secret:
   `STOCK_URL_ROVER` = share link of your stock images (Google Drive file
   shared as "anyone with the link", or a direct URL). Same with
   `STOCK_URL_RUBYFISH` for rubyfish.
3. Actions -> "Build ROM" -> Run workflow. The zip is under Artifacts.

## Day to day

Edit files on github.com (or with git) and commit to `main`. Any change in
`devices/`, `config/`, `overlay/` or `builder/` starts a new build.

## Custom kernel

For rubyfish the newest release of `PentWatch/PentwatchOS-ticwatch-kernel` is
used automatically (its AnyKernel3 zip). To change it, create a repository
variable (Settings -> Secrets and variables -> Actions -> Variables):
`KERNEL_SOURCE_RUBYFISH` / `KERNEL_SOURCE_ROVER` = `owner/repo` or a direct
zip URL. A kernel committed in `devices/<device>/kernel/` always wins.

## Stock images

The link must point to one file: an image, or an archive (.zip, .tar.gz, .7z)
with `system.img` + `vendor.img` (+ `boot.img`, needed for a custom kernel).
The official Mobvoi fastboot package (`*_STOCK_FASTBOOT_*.zip`) works as-is. TWRP backup files
`system_image.emmc.win`, `vendor_image.emmc.win` and `boot.emmc.win` work too
(make the backup with compression disabled).
