# syntax=docker/dockerfile:1
#
# node-build — the builder image for the storefronts, so that a fleet's
# frontend build stops being "whatever `node:22` resolved to that day".
#
# Why it is here at all: both fleets DO build frontends in Docker.
#
#   One fleet's frontend build script builds the storefront's dist-carrier
#   image ON THE STAND (`FROM node:22-alpine AS build` + `npm ci` +
#   `npm run build`), because that storefront repo has no remote and its
#   GitHub Actions workflow therefore never runs.
#
#   The same fleet's e2e runner Dockerfile builds two more node images on the
#   stand: `gates` (tsc/eslint/vitest) and `probes` (the same plus
#   playwright's chromium, ~3.4 GB).
#
# What this image does NOT try to be: a cache of anybody's node_modules.
# `npm ci` is per-project by construction and there is nothing to prebuild.
# What it IS is a pinned, dated, scanned toolchain — the same thing
# python-base is for the backends — so that "the storefront build broke and
# nothing changed" stops being possible.
#
# node:22-bookworm-slim, not alpine: the e2e stage the same fleet builds needs
# glibc for playwright's chromium (alpine gives it a browser it cannot
# dynamically link), and one builder image that serves both the dist build and
# the gates is worth more than a 40 MB saving on the one that does not.
# Chromium itself stays OUT of this image — see e2e-runner.Dockerfile's own
# header for why that layer belongs where it is used.

FROM node:22-bookworm-slim

LABEL org.opencontainers.image.source="https://github.com/usestapel/stapel-images" \
      org.opencontainers.image.title="stapel node-build" \
      org.opencontainers.image.description="Node 22 toolchain for Stapel storefront builds" \
      org.opencontainers.image.licenses="MIT"

# git: a storefront build reads its own sha in places, and npm resolves git
# dependencies. ca-certificates: named for the same reason python-base names
# it — the trust store npm registry access depends on should not be an
# accident of the upstream image.
RUN apt-get update \
    && apt-get install -y --no-install-recommends git ca-certificates \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# corepack ships with node 22 and is what makes a repo's `packageManager`
# field authoritative. Enabled, not used: a project that pins pnpm or yarn
# gets it; a project on npm (both fleets today) notices nothing.
RUN corepack enable

ENV NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false

WORKDIR /app

# The upstream image already ships an unprivileged `node` user (uid 1000) and
# this image keeps it, rather than minting a `stapel` one: every published
# node tutorial, every CI cache path and every `--user` flag in the wild
# assumes that name, and a base image is the wrong place to be original.
RUN chown node:node /app
USER node
