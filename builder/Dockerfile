# PentWatch ROM builder image.
# Unpacks stock Mobvoi images, applies replace/ and patches/ trees,
# and repacks a TWRP-flashable zip. Needs --privileged for loop mounts.
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
        bash ca-certificates coreutils findutils file \
        e2fsprogs attr android-sdk-libsparse-utils \
        zipalign openjdk-17-jre-headless curl \
        python3 zip unzip util-linux mkbootimg \
    && rm -rf /var/lib/apt/lists/*

# Official apktool: the distro package (2.7) cannot rebuild ClockworkSettings.
ARG APKTOOL_VERSION=2.12.1
ARG APKTOOL_SHA256=66cf4524a4a45a7f56567d08b2c9b6ec237bcdd78cee69fd4a59c8a0243aeafa
RUN curl -fsSL -o /usr/local/lib/apktool.jar \
        "https://github.com/iBotPeaches/Apktool/releases/download/v${APKTOOL_VERSION}/apktool_${APKTOOL_VERSION}.jar" \
    && echo "${APKTOOL_SHA256}  /usr/local/lib/apktool.jar" | sha256sum -c - \
    && printf '#!/bin/sh\nexec java -jar /usr/local/lib/apktool.jar "$@"\n' > /usr/local/bin/apktool \
    && chmod 0755 /usr/local/bin/apktool

COPY scripts/ /opt/pentwatch/scripts/
COPY flash/   /opt/pentwatch/flash/
RUN chmod +x /opt/pentwatch/scripts/*.sh /opt/pentwatch/scripts/*.py

# /work is the bind-mounted host volume (stock images, ROM repo, output).
WORKDIR /work
ENTRYPOINT ["/opt/pentwatch/scripts/build.sh"]
