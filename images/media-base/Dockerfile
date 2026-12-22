# syntax=docker/dockerfile:1
#
# media-base — python-base plus the two system libraries the estate's media
# services shell out to or link against: ffmpeg and libvips.
#
# Who needs it, and for what (measured 2026-09-13; fleet C and fleet M are
# the two client fleets surveyed — see requirements-base.txt for the roster):
#
#   fleet M, recordings  ffmpeg — the convert pipeline worker normalizes
#                        audio, and today the service Dockerfile carries its
#                        own `apt-get install ffmpeg` layer.
#   fleet M, cdn         libvips — stapel-cdn[images] pulls pyvips, which
#                        since stapel-cdn 0.10 is the ONLY image decoder that
#                        library has: upload validation, admin validation,
#                        URL-import format detection and every Image.save()
#                        dimension read all go through it.
#   fleet C, cdn         the same, plus the libheif codec plugins behind
#                        STAPEL_CDN["ALLOWED_IMAGE_EXTENSIONS"]. Its
#                        Dockerfile is 2 stages and ~20 lines today, entirely
#                        because of this.
#
# Who does NOT: the other 14. That is the point of a separate image — the
# ffmpeg layer alone is ~250 MB of codecs that a notifications service has no
# business carrying (stapel-cdn's own cdn-modularity.md §3 says as much: the
# ffmpeg apt layer belongs in a prod image and never in a devcontainer).
#
# NOT here, and this was checked rather than assumed: libsndfile, sox and the
# python bindings around them (soundfile, librosa, pydub). Nothing in
# stapel-recordings or in either fleet references any of them — every audio
# operation in the estate shells out to ffmpeg/ffprobe. An unused 40 MB of
# audio library in a base image is 40 MB in seventeen pulls.

ARG PYTHON_BASE=ghcr.io/usestapel/stapel-images/python-base:1
ARG APT_MIRROR=deb.debian.org
ARG PYVIPS_VERSION=3.1.1

# ─────────────────────────────────────────────────────────────────────────────
# Stage 1 — build the pyvips wheel. pyvips binds the SYSTEM libvips through
# cffi and has no wheel for this platform, so it compiles; that needs
# libvips-dev, pkg-config and a toolchain, none of which may reach the
# runtime. Same base image in both stages, so the wheel's ABI matches.
# ─────────────────────────────────────────────────────────────────────────────
FROM ${PYTHON_BASE} AS vips-builder
ARG APT_MIRROR
ARG PYVIPS_VERSION
USER root
RUN sed -i "s|deb.debian.org|${APT_MIRROR}|g" /etc/apt/sources.list.d/debian.sources 2>/dev/null || true
RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential libvips-dev pkg-config \
    && rm -rf /var/lib/apt/lists/*
RUN pip wheel --no-cache-dir --wheel-dir /wheels "pyvips==${PYVIPS_VERSION}"

# ─────────────────────────────────────────────────────────────────────────────
# Stage 2 — the runtime. No compiler, no -dev headers.
# ─────────────────────────────────────────────────────────────────────────────
FROM ${PYTHON_BASE}
ARG APT_MIRROR
ARG PYVIPS_VERSION

LABEL org.opencontainers.image.source="https://github.com/usestapel/stapel-images" \
      org.opencontainers.image.title="stapel media-base" \
      org.opencontainers.image.description="python-base + ffmpeg + libvips/libheif for the CDN and recordings services" \
      org.opencontainers.image.licenses="MIT"

USER root
RUN sed -i "s|deb.debian.org|${APT_MIRROR}|g" /etc/apt/sources.list.d/debian.sources 2>/dev/null || true

# libvips42t64 is the trixie package name (bookworm calls it libvips42) — one
# more reason python-base pins the distribution and not just the Python minor.
# The two libheif plugins are separate packages on trixie and are not pulled
# by libvips: without them libvips opens a HEIC and reports "unsupported",
# which is the failure that fleet's CDN service was built to stop having.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ffmpeg \
        libvips42t64 \
        libheif-plugin-libde265 \
        libheif-plugin-dav1d \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

RUN --mount=type=bind,from=vips-builder,source=/wheels,target=/wheels \
    pip install --no-cache-dir --no-index --find-links=/wheels "pyvips==${PYVIPS_VERSION}" \
    && chown -R stapel:stapel /opt/venv

USER stapel
