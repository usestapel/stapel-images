# syntax=docker/dockerfile:1
#
# python-base — the layer that 17 of the 17 Stapel services in the two fleets
# were each building for themselves, on the host they run on.
#
# What a service Dockerfile becomes once it inherits this:
#
#   FROM ghcr.io/usestapel/stapel-images/python-base:<tag>
#   COPY svc-x/requirements.txt .
#   RUN pip install --no-cache-dir -r requirements.txt
#   COPY svc-x .
#   CMD ["gunicorn", "config.wsgi:application", "--bind", "0.0.0.0:8000"]
#
# — and that pip step resolves against a site-packages that already holds
# Django, DRF, drf-spectacular, psycopg's prebuilt libpq, confluent-kafka's
# librdkafka, cryptography, uvloop and httptools. See requirements-base.txt
# for what is in the set and the measured share of the estate that reaches it.

# Which Debian mirror apt talks to. Carried over from a client fleet's own
# Dockerfiles, where it is not a preference: `deb.debian.org` is Fastly
# anycast, and that fleet's stand reaches neither its IPv4 nor its IPv6
# address, while mirror.yandex.ru and cloudfront.debian.net answer 200. The
# default stays upstream; only a build that needs to says otherwise.
ARG APT_MIRROR=deb.debian.org

# Pinned to the distribution, not just the Python minor. `python:3.14-slim`
# is a moving target — it changed Debian release under the fleets once
# already, which is how one fleet's CDN service came to name `libvips42t64`
# (trixie) while its siblings name plain `python:3.12-slim`. trixie because
# that service already runs it in production, so media-base's apt package
# names are copied from a build that demonstrably works rather than guessed.
#
# 3.14, not 3.12: fleet M already runs 3.14 in production, and every compiled
# pin in requirements-base.txt publishes a cp314 manylinux x86_64 wheel
# (checked 2026-09-13: psycopg-binary, confluent-kafka, cryptography, uvloop,
# httptools). The set resolves clean for linux/cp314 — see VERSIONS.md.
FROM python:3.14-slim-trixie

ARG APT_MIRROR

LABEL org.opencontainers.image.source="https://github.com/usestapel/stapel-images" \
      org.opencontainers.image.title="stapel python-base" \
      org.opencontainers.image.description="Python 3.14 + the wheel set shared by every Stapel service" \
      org.opencontainers.image.licenses="MIT"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

RUN sed -i "s|deb.debian.org|${APT_MIRROR}|g" /etc/apt/sources.list.d/debian.sources 2>/dev/null || true

# ─── Runtime system packages ────────────────────────────────────────────────
# postgresql-client  17/17 — every service's bootstrap waits on the database
#                    with pg_isready / psql before migrating.
# curl               the healthcheck helper below, and nothing else.
# git                1/17 today (one fleet's catalogue service installs two
#                    requirements from an immutable git tag whose PyPI release
#                    does not exist yet). Kept because the alternative — a
#                    service that adds a git requirement discovering at build
#                    time that its base cannot fetch it — costs far more than
#                    the ~18 MB, and because a fleet that pins to a tag is a
#                    fleet that will do it again.
# ca-certificates    present in the python image already; named so that a
#                    future slimming of that image cannot silently remove the
#                    trust store from under pip and requests.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        postgresql-client \
        curl \
        git \
        ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# ─── The non-root user, and the virtualenv that makes it work ───────────────
# The point of /opt/venv is not isolation, it is WRITABILITY. A base image
# that ends with `USER stapel` and installs into the system site-packages
# forces every child Dockerfile to write `USER root` before its
# `pip install -r requirements.txt` and `USER stapel` after — three lines the
# migration would have to add to seventeen files and that one of them would
# eventually forget, producing a service that quietly runs as root again.
# With the venv owned by the same unprivileged user, a child's pip install is
# just a pip install.
#
# 10001 rather than an auto-allocated id: it is above the range Debian hands
# to system accounts, so a bind-mounted host directory has one predictable
# owner across every image in this repo and across both fleets.
#
# /app/staticfiles, /app/media and /app/var are the mount points and default
# roots of STATIC_ROOT/MEDIA_ROOT in a generated service. Docker seeds an
# empty named volume with the owner of its mount point in the image; a point
# the image lacks is created root-owned, and uid 10001 then fails
# stapel_core.storage.E002 on the first boot.
RUN groupadd --gid 10001 stapel \
    && useradd --uid 10001 --gid 10001 --create-home --shell /usr/sbin/nologin stapel \
    && python -m venv /opt/venv \
    && chown -R stapel:stapel /opt/venv \
    && mkdir -p /app/staticfiles /app/media /app/var \
    && chown stapel:stapel /app /app/staticfiles /app/media /app/var

ENV VIRTUAL_ENV=/opt/venv \
    PATH="/opt/venv/bin:${PATH}"

# ─── The wheel set ──────────────────────────────────────────────────────────
# build-essential is installed and removed inside ONE layer, so the final
# image carries no compiler. Today every pin in requirements-base.txt resolves
# to a manylinux wheel and the toolchain is not strictly needed; it is here so
# that the day one of them ships an sdist for cp314, this image keeps building
# instead of failing — and so that the runtime's compiler-free property is a
# property of the image rather than an accident of what PyPI happened to have.
#
# A child that DOES need a compiler (a requirement with no wheel) adds its own
# builder stage, the way a fleet's CDN service already does for pyvips. That
# is the supported pattern and it is why media-base exists.
COPY images/python-base/requirements-base.txt /opt/requirements-base.txt
RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential \
    && pip install --no-cache-dir --upgrade pip setuptools wheel \
    && pip install --no-cache-dir -r /opt/requirements-base.txt \
    && apt-get purge -y --auto-remove build-essential \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* \
    && chown -R stapel:stapel /opt/venv

# ─── The entrypoint, and the gunicorn config it pairs with ──────────────────
# stapel-entrypoint prepares PROMETHEUS_MULTIPROC_DIR (creates it, and wipes
# the previous run's pid-named .db files, which a restarted container would
# otherwise adopt as its own) and then `exec "$@"`. With the variable unset it
# does nothing, so a child image that only sets CMD is unaffected; a child
# that sets its own ENTRYPOINT overrides it, as it always could.
#
# /etc/stapel/gunicorn.conf.py carries the two hooks a command line cannot
# express — on_starting (prepare the directory before the first fork) and
# child_exit (retire a dead worker's live gauges, so a flag it raised cannot
# outlive it). A service names it with `-c /etc/stapel/gunicorn.conf.py`;
# nothing here forces it on, because a deployment with its own config file
# should compose the hooks rather than be given a second one.
#
# Why this is in the base image at all: the alternative is seventeen services
# each remembering two lines, and the failure mode of forgetting them is not
# an error — it is a dashboard that quietly reports one worker's share of the
# truth.
COPY images/python-base/stapel-entrypoint /usr/local/bin/stapel-entrypoint
COPY images/python-base/stapel-gunicorn.conf.py /etc/stapel/gunicorn.conf.py
RUN chmod 0755 /usr/local/bin/stapel-entrypoint \
    && chmod 0644 /etc/stapel/gunicorn.conf.py

ENTRYPOINT ["stapel-entrypoint"]

# ─── The healthcheck helper ─────────────────────────────────────────────────
# No HEALTHCHECK instruction here: a base image cannot know the URL prefix its
# service mounted, and a base-level HEALTHCHECK that probes the wrong path is
# an image that reports itself unhealthy forever. The helper is provided; the
# service (or its compose file) names the path.
COPY images/python-base/stapel-healthcheck /usr/local/bin/stapel-healthcheck
RUN chmod 0755 /usr/local/bin/stapel-healthcheck

WORKDIR /app
USER stapel

# No CMD. A base image with a CMD is a base image that starts something
# plausible when a child forgot to say what to run, which is worse than
# refusing to start.
