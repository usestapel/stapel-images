#!/bin/sh
# ci/build.sh NAME... — build, smoke and (unless PUSH=no) push each named image
# for ONE architecture, the one this runner is.
#
# Environment:
#   REGISTRY_PREFIX  registry path the images live under
#   IMAGE_TAG        the pipeline's one tag (<YYYYMMDD>-<sha8>)
#   MAJOR            the moving tag, used here only as the layer cache
#   ARCH             amd64 | arm64 — must be the runner's own architecture
#   PUSH             "no" on merge requests; anything else pushes
#   STAPEL_TOOLS_REF stapel-runtime only
#
# The order is the whole design: build, then SMOKE, then push. An image that
# cannot do what it claims never reaches the registry.
#
# What this pushes is `<name>:<IMAGE_TAG>-<ARCH>` and nothing else. The names
# consumers pin — `<name>:<IMAGE_TAG>` and `<name>:<MAJOR>` — are multi-arch
# indexes, written by the manifest jobs only after BOTH architectures have
# been pushed (see .gitlab-ci.yml).
#
# A derived image is built FROM `<parent>:<IMAGE_TAG>-<ARCH>`: the same-arch
# parent of the same pipeline. Callers build a chain in one job, so that
# reference is the image this script just built in the same daemon — on a
# merge request it is never pushed, and the build still finds it locally.
set -eu

: "${REGISTRY_PREFIX:?}" "${IMAGE_TAG:?}" "${MAJOR:?}" "${ARCH:?}"

case "$ARCH" in
  amd64) UNAME_M=x86_64 ;;
  arm64) UNAME_M=aarch64 ;;
  *) echo "ARCH must be amd64 or arm64, got '$ARCH'" >&2; exit 2 ;;
esac

# No emulation, ever: a daemon that is not the architecture it was asked to
# build for is a misrouted job, and QEMU would turn it into a silent hour.
# The daemon is asked, not `uname`: it is the daemon that builds.
host="$(docker info -f '{{.Architecture}}')"
if [ "$host" != "$UNAME_M" ]; then
  echo "the docker daemon is $host, ARCH=$ARCH wants $UNAME_M — refusing to emulate" >&2
  exit 2
fi

parent() { echo "${REGISTRY_PREFIX}/$1:${IMAGE_TAG}-${ARCH}"; }

# The loop's word list is expanded once, so reusing "$@" for each image's
# build arguments below does not disturb it.
for NAME in "$@"; do
  IMAGE="${REGISTRY_PREFIX}/${NAME}"
  REF="${IMAGE}:${IMAGE_TAG}-${ARCH}"

  case "$NAME" in
    python-base|node-build)
      set -- ;;
    media-base)
      set -- --build-arg "PYTHON_BASE=$(parent python-base)" ;;
    ml-base)
      set -- --build-arg "MEDIA_BASE=$(parent media-base)" ;;
    stapel-runtime)
      set -- --build-arg "MEDIA_BASE=$(parent media-base)" \
             --build-arg "STAPEL_TOOLS_REF=${STAPEL_TOOLS_REF:?}" \
             --build-arg "IMAGE_TAG=${IMAGE_TAG}" ;;
    *)
      echo "unknown image '$NAME'" >&2; exit 2 ;;
  esac

  echo "=== ${NAME}: build ${REF} ==="
  start=$(date +%s)
  # Warm the layer cache from the moving tag, this architecture's half of it.
  # `|| true`: the first build of an image or of an architecture has nothing
  # to pull, and that is not a failure.
  docker pull --platform "linux/${ARCH}" "${IMAGE}:${MAJOR}" || true
  docker build \
    --platform "linux/${ARCH}" \
    --build-arg BUILDKIT_INLINE_CACHE=1 \
    "$@" \
    --cache-from "${IMAGE}:${MAJOR}" \
    -f "images/${NAME}/Dockerfile" \
    -t "${REF}" \
    .
  echo "built in $(( $(date +%s) - start )) s"

  echo "=== ${NAME}: smoke (${ARCH}) ==="
  built_arch="$(docker image inspect -f '{{.Architecture}}' "${REF}")"
  ran_arch="$(docker run --rm --entrypoint uname "${REF}" -m)"
  if [ "$built_arch" != "$ARCH" ] || [ "$ran_arch" != "$UNAME_M" ]; then
    echo "image says $built_arch and runs as $ran_arch; wanted $ARCH/$UNAME_M" >&2
    exit 1
  fi
  echo "architecture ${built_arch}, runs as ${ran_arch}"
  docker run --rm -i "${REF}" sh -s < "images/${NAME}/smoke.sh"

  echo "=== ${NAME}: size ==="
  docker image ls "${IMAGE}"

  if [ "${PUSH:-yes}" = "no" ]; then
    echo "PUSH=no — ${REF} built and smoked, not pushed (merge request pipeline)"
  else
    # ghcr.io intermittently answers "unknown blob" while cross-repository
    # blob mounts of two parallel pushes race; the retry makes it a re-push.
    n=0
    until docker push "${REF}"; do
      n=$((n + 1))
      [ "$n" -lt 4 ] || { echo "push of ${REF} failed ${n} times" >&2; exit 1; }
      echo "push failed, retry ${n}/3 in $((n * 15)) s" >&2
      sleep $((n * 15))
    done
    echo "pushed ${REF}"
  fi
done
