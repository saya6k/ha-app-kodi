# DRAFT — Phase 1 bring-up image for the Kodi Home Assistant app.
#
# This Debian Kodi package is enough to prototype GBM/DRM video output, CEC,
# ALSA HDMI audio and the HA app lifecycle. Raspberry Pi 5 HEVC hardware
# decoding needs an rpi-ffmpeg (V4L2 Request API) + Kodi build and is tracked
# in PLAN.md Phase 2 (LibreELEC-derived or custom-built payload).
ARG BUILD_FROM=ghcr.io/home-assistant/base-debian:trixie

FROM ${BUILD_FROM}

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive

# The base image is labeled io.hass.type=base; Supervisor's own value is "app".
LABEL io.hass.type="app"

RUN \
    apt-get update \
    && apt-get install -y --no-install-recommends \
        alsa-utils \
        cec-utils \
        dbus \
        jq \
        kodi \
        libasound2-plugins \
        libdrm2 \
        libegl1 \
        libgbm1 \
        libgles2 \
        libinput10 \
        libudev1 \
        mesa-utils \
        udev \
        v4l-utils \
    && rm -rf /var/lib/apt/lists/*

COPY rootfs /

RUN chmod +x /etc/s6-overlay/s6-rc.d/kodi/run

# TODO Phase 1: healthcheck once Kodi's webserver/JSON-RPC port is known.
# HEALTHCHECK --start-period=30s CMD curl -fsS http://127.0.0.1:8080/jsonrpc || exit 1
