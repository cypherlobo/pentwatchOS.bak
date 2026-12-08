"""Stub for the AOSP 'gki' module.

Some distro builds of mkbootimg (e.g. Ubuntu 24.04) import this module but do
not ship it. It is only needed to sign GKI boot images (header v4), which
these Android 9 watches never use.
"""


def generate_gki_certificate(*args, **kwargs):
    raise RuntimeError("GKI certificate generation is not supported by this stub")
