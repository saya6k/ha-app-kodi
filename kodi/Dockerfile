# DRAFT — Phase 0/1 bring-up image for the Kodi Home Assistant app.
#
# Kodi, FFmpeg, libcec (and Mesa where newer) come from the Raspberry Pi apt
# repository ("rpt" builds, epoch 3: wins over Debian's epoch 2 packages).
# Those builds carry the Pi patches (V4L2 Request HEVC / DRM PRIME) that stock
# Debian lacks. Phase 0 must still confirm HEVC hardware decoding actually works
# through /dev/video19 (SPEC.md §7.2, PLAN.md §3 candidate 0).
ARG BUILD_FROM=ghcr.io/home-assistant/base-debian:trixie

FROM ${BUILD_FROM}

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive
# s6-overlay defaults to 3 s before SIGKILL, which would cut Kodi's DB flush
# short. 20 s + S6_KILL_GRACETIME (3 s default) stays under config.yaml timeout: 30.
ENV S6_SERVICES_GRACETIME=20000

# The base image is labeled io.hass.type=base; Supervisor's own value is "app".
LABEL io.hass.type="app"

RUN \
    curl -fsSL https://archive.raspberrypi.com/debian/raspberrypi.gpg.key \
        -o /usr/share/keyrings/raspberrypi-archive-keyring.asc \
    && printf '%s\n' \
        'Types: deb' \
        'URIs: https://archive.raspberrypi.com/debian/' \
        'Suites: trixie' \
        'Components: main' \
        'Signed-By: /usr/share/keyrings/raspberrypi-archive-keyring.asc' \
        > /etc/apt/sources.list.d/raspi.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        alsa-utils \
        cec-utils \
        dbus \
        jq \
        kodi \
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
        udev \
        v4l-utils \
    && rm -rf /var/lib/apt/lists/* \
    && if ! dpkg-query -W -f='${Version}\n' kodi-bin | grep -q '+rpt'; then \
        echo "kodi-bin is not the Raspberry Pi (+rpt) build" >&2; exit 1; \
    fi

COPY rootfs /

RUN chmod +x /etc/s6-overlay/s6-rc.d/kodi/run /etc/s6-overlay/s6-rc.d/kodi/finish

# TODO Phase 1: process-based healthcheck. The webserver is off by default and
# password-protected, so an HTTP probe cannot be the health signal.
