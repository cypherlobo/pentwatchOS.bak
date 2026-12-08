# PentWatch ROM builder image.
# Unpacks stock Mobvoi images, applies replace/ and patches/ trees,
# and repacks a TWRP-flashable zip. Needs --privileged for loop mounts.
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
        bash ca-certificates coreutils findutils file \
        e2fsprogs attr android-sdk-libsparse-utils \
        apktool zipalign openjdk-17-jre-headless \
        python3 zip unzip util-linux \
    && rm -rf /var/lib/apt/lists/*

COPY scripts/ /opt/pentwatch/scripts/
COPY flash/   /opt/pentwatch/flash/
RUN chmod +x /opt/pentwatch/scripts/*.sh /opt/pentwatch/scripts/*.py

# /work is the bind-mounted host volume (stock images, ROM repo, output).
WORKDIR /work
ENTRYPOINT ["/opt/pentwatch/scripts/build.sh"]
