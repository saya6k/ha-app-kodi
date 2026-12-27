# Kodi Home Assistant app for Raspberry Pi 5.
#
# Kodi, FFmpeg, libcec (and Mesa where newer) come from the Raspberry Pi apt
# repository ("rpt" builds, epoch 3: wins over Debian's epoch 2 packages).
# Those builds carry the Pi patches (V4L2 Request HEVC / DRM PRIME) that stock
# Debian lacks. Phase 0 must still confirm HEVC hardware decoding actually works
# through /dev/video19 (SPEC.md §7.2, PLAN.md §3 candidate 0).
ARG BUILD_FROM=ghcr.io/home-assistant/base-debian:trixie

FROM ${BUILD_FROM} AS shim
RUN apt-get update \
    && apt-get install -y --no-install-recommends gcc libc6-dev \
    && rm -rf /var/lib/apt/lists/*
COPY dmaheap-shim/dmaheap_shim.c /src/
RUN gcc -O2 -Wall -Werror -shared -fPIC -o /src/dmaheap_shim.so /src/dmaheap_shim.c -ldl

FROM ${BUILD_FROM}

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive
# s6-overlay defaults to 3 s before SIGKILL, which would cut Kodi's DB flush
# short. 20 s + S6_KILL_GRACETIME (3 s default) stays under config.yaml timeout: 30.
ENV S6_SERVICES_GRACETIME=20000

# The base image is labeled io.hass.type=base; Supervisor's own value is "app".
LABEL io.hass.type="app"

# The legacy raspberrypi.gpg.key has only SHA1 binding signatures, which
# trixie's sqv rejects since 2026-02-01; take the keyring package instead,
# pinned by hash.
ARG RPI_KEYRING_DEB=raspberrypi-archive-keyring_2025.1+rpt1_all.deb
ARG RPI_KEYRING_SHA256=2e727149d7acb8cc7f604e66d0049161039c8aa1eaf1175e54f9e69d963d60e4

RUN \
    curl -fsSL -o /tmp/keyring.deb \
        "https://archive.raspberrypi.com/debian/pool/main/r/raspberrypi-archive-keyring/${RPI_KEYRING_DEB}" \
    && echo "${RPI_KEYRING_SHA256}  /tmp/keyring.deb" | sha256sum -c - \
    && dpkg-deb --fsys-tarfile /tmp/keyring.deb \
        | tar -xO ./usr/share/keyrings/raspberrypi-archive-keyring.pgp \
        > /usr/share/keyrings/raspberrypi-archive-keyring.pgp \
    && rm /tmp/keyring.deb \
    && printf '%s\n' \
        'Types: deb' \
        'URIs: https://archive.raspberrypi.com/debian/' \
        'Suites: trixie' \
        'Components: main' \
        'Signed-By: /usr/share/keyrings/raspberrypi-archive-keyring.pgp' \
        > /etc/apt/sources.list.d/raspi.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        alsa-utils \
        cec-utils \
        dbus \
        ffmpeg \
        fonts-noto-cjk \
        fonts-noto-core \
        fonts-noto-mono \
        fonts-roboto-unhinted \
        jq \
        kodi \
        kodi-inputstream-adaptive \
        kodi-inputstream-ffmpegdirect \
        kodi-pvr-iptvsimple \
        libasound2-plugins \
        libcec7 \
        libdrm-tests \
        libdrm2 \
        libegl-mesa0 \
        libegl1 \
        libgbm1 \
        libgl1-mesa-dri \
        libgles2 \
        libinput10 \
        libudev1 \
        mesa-utils \
        pulseaudio-utils \
        udev \
        v4l-utils \
    && rm -rf /var/lib/apt/lists/* \
    && if ! dpkg-query -W -f='${Version}\n' kodi-bin | grep -q '+rpt'; then \
        echo "kodi-bin is not the Raspberry Pi (+rpt) build" >&2; exit 1; \
    fi

COPY rootfs /
COPY --from=shim /src/dmaheap_shim.so /usr/local/lib/dmaheap_shim.so

RUN chmod +x /etc/s6-overlay/s6-rc.d/kodi/run /etc/s6-overlay/s6-rc.d/kodi/finish \
    /usr/local/bin/kodi-probe /usr/local/bin/kodi-apply-settings /usr/local/bin/kodi-pulse-card

# TODO Phase 1: process-based healthcheck. The webserver is off by default and
# password-protected, so an HTTP probe cannot be the health signal.
