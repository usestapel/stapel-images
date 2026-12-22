# syntax=docker/dockerfile:1
#
# ml-base — CPU torch, prebuilt.
#
# This image exists for ONE service, and it is named so the next person can
# check whether that is still true: the meetings fleet's diarization service
# (self-hosted pyannote speaker diarization). See requirements-ml.txt for the
# survey that established nothing else in either fleet runs a model
# in-process.
#
# FROM media-base rather than python-base: that service's own Dockerfile
# installs ffmpeg, because it normalizes every input (webm/mp4 -> 16k mono
# wav) and reads durations with ffprobe before the model ever sees the audio.
# That is media-base's ffmpeg layer exactly. It also brings libvips along,
# which this consumer does not use — ~25 MB inside an image that torch alone
# makes ~2 GB, against the cost of a second, separately-maintained ffmpeg
# layer that would drift from the first one. The trade is stated here rather
# than being a thing someone discovers.
#
# CPU, not CUDA. The consumer runs CPU today and says so in its own header:
# an hour-long meeting takes tens of minutes, and GPU is a deploy option that
# switches the torch index and runs on a GPU host, with app.py auto-detecting
# CUDA. A cuda-base would be a THIRD multi-gigabyte image with no consumer,
# so it is not built. When a GPU host appears, it gets its own image here and
# a line in VERSIONS.md.

ARG MEDIA_BASE=ghcr.io/usestapel/stapel-images/media-base:1

FROM ${MEDIA_BASE}

LABEL org.opencontainers.image.source="https://github.com/usestapel/stapel-images" \
      org.opencontainers.image.title="stapel ml-base" \
      org.opencontainers.image.description="media-base + CPU torch/torchaudio for the diarization service" \
      org.opencontainers.image.licenses="MIT"

USER root

# `--extra-index-url` lives in the requirements file, not on this line, so the
# index the wheels come from is versioned next to the pins that need it.
COPY images/ml-base/requirements-ml.txt /opt/requirements-ml.txt
RUN pip install --no-cache-dir -r /opt/requirements-ml.txt \
    && chown -R stapel:stapel /opt/venv

# Hugging Face cache. The consumer does NOT bake the gated pyannote models
# into its image — it downloads them on first use with HF_TOKEN and caches
# them on a mounted volume. Setting HF_HOME here means a consumer that forgets
# the mount fills a container layer instead of writing to a path it cannot
# create; /data is the mount point that fleet already uses.
ENV HF_HOME=/data
RUN mkdir -p /data && chown stapel:stapel /data

USER stapel
