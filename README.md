# PentWatch ROM

Wear OS custom ROM for Mobvoi TicWatch Pro 3 (`rover`, `rubyfish`). Everything builds on GitHub Actions.

## Layout

```
devices/<device>/replace/system/...   files copied over the stock system
devices/<device>/replace/vendor/...   files copied over the stock vendor
devices/<device>/patches/<App>.apk/   strings.xml.part overrides for stock apps
config/deletefiles.txt                stock files removed before building
overlay/<device>/system/...           your own files, copied last
builder/                              build pipeline (scripts, installer)
tools/                                stock image download/upload helpers
```

## First time

1. Actions -> "Import OneOS (run once)" -> Run workflow. Fills `devices/` and `config/`.
2. Settings -> Secrets and variables -> Actions -> New repository secret:
   `STOCK_URL_ROVER` = share link of your stock images (Google Drive file
   shared as "anyone with the link", or a direct URL). Same for
   `STOCK_URL_RUBYFISH` if you build those.
3. Actions -> "Build ROM" -> Run workflow. The zip is under Artifacts.

## Day to day

Edit files on github.com (or with git) and commit to `main`. Any change in
`devices/`, `config/`, `overlay/` or `builder/` starts a new build.

## Stock images

The link must point to one file: an image, or an archive (.zip, .tar.gz, .7z)
with `system.img` + `vendor.img` (+ `boot.img`). TWRP backup files
`system_image.emmc.win`, `vendor_image.emmc.win` and `boot.emmc.win` work too
(make the backup with compression disabled).
