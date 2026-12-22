# syntax=docker/dockerfile:1
#
# stapel-runtime — media-base plus the catalog's pinned stapel closure: every
# library a scaffolded composite (booking, classified, shop, social) installs,
# with the stapel-* libraries at exactly the catalog's pins.
#
# A project generated with `stapel-create-project --image-base fleet` builds
# its backend FROM this image. Its own `pip install -r requirements.txt` is
# then a no-op when its pins match the manifest, or a thin delta when they do
# not, and the ~1 GB closure is stored once per host instead of once per
# preview image.
#
# FROM media-base, not python-base: every composite selects stapel-cdn[images]
# (pyvips over the system libvips and the libheif plugins), and a single
# runtime keeps a single copy of the closure on a host.
#
# The closure is not written by hand. stapel-tools scaffolds every composite
# the way Studio does and emits the union of their requirements
# (`stapel-runtime-image emit`), at STAPEL_TOOLS_REF — set once, in
# .gitlab-ci.yml, and moved with a stapel release train.
#
# What it ships besides the venv:
#   /etc/stapel-runtime/manifest.json      every installed distribution and
#                                          its version, the tag, the tools ref
#   /etc/stapel-runtime/composites/*.txt   each composite's requirements as the
#                                          scaffold writes them
#   stapel-runtime-check REQ...            "would pip install -r REQ change this
#                                          image?" — exit 1 if anything installs

ARG MEDIA_BASE=ghcr.io/usestapel/stapel-images/media-base:1

FROM ${MEDIA_BASE} AS closure
ARG STAPEL_TOOLS_REF
RUN test -n "${STAPEL_TOOLS_REF}" || { echo "STAPEL_TOOLS_REF is required (see .gitlab-ci.yml)" >&2; exit 1; }
RUN python -m venv /tmp/tools \
    && /tmp/tools/bin/pip install --no-cache-dir \
        "stapel-tools @ git+https://github.com/usestapel/stapel-tools@${STAPEL_TOOLS_REF}" \
    && /tmp/tools/bin/stapel-runtime-image emit --out /tmp/closure

FROM ${MEDIA_BASE}
ARG STAPEL_TOOLS_REF

LABEL org.opencontainers.image.source="https://github.com/usestapel/stapel-images" \
      org.opencontainers.image.title="stapel stapel-runtime" \
      org.opencontainers.image.description="media-base + the catalog's pinned stapel closure for generated projects" \
      org.opencontainers.image.licenses="MIT"

USER root
COPY --from=closure /tmp/closure /etc/stapel-runtime
COPY images/stapel-runtime/write-manifest.py /etc/stapel-runtime/write-manifest.py
COPY images/stapel-runtime/stapel-runtime-check /usr/local/bin/stapel-runtime-check
RUN chmod 0755 /usr/local/bin/stapel-runtime-check \
    && chown -R stapel:stapel /etc/stapel-runtime
USER stapel

RUN pip install --no-cache-dir -r /etc/stapel-runtime/requirements-runtime.txt

# Last, so a new pipeline tag only rebuilds this layer.
ARG IMAGE_TAG=dev
RUN python /etc/stapel-runtime/write-manifest.py --tag "${IMAGE_TAG}" --tools-ref "${STAPEL_TOOLS_REF}"
