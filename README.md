# stapel-images

Base container images for Stapel services. Heavy layers are built once, on
CI, and inherited — instead of being rebuilt on every host that runs a
service.

**Registry (canonical):** `ghcr.io/usestapel/stapel-images/<name>` — public, no login needed to pull.
**Mirror:** `registry.gitlab.com/stapel-studio/stapel-images/<name>` (private; same tags up to `20261119-d6b695c0`, new tags are published to ghcr first).
**License:** MIT

## Why

This repo was built from a survey of two client fleets — referred to
throughout as **fleet M** (a meetings/recordings product, 8 Stapel services)
and **fleet C** (a classifieds marketplace, 9). Both built their service
images on the host that serves them. Every service Dockerfile in either fleet
started
from `python:3.12-slim` (or from a legacy base image outside this
organisation) and then, per service, ran `apt-get install`, resolved the same
dependency closure from PyPI and compiled the same extensions. Seventeen
times, on machines that were simultaneously answering requests.

Three costs, in rising order:

1. **Time.** The same closure — Django, DRF, drf-spectacular, psycopg's libpq,
   confluent-kafka's librdkafka, cryptography — resolved and installed once
   per service.
2. **Memory and CPU on a serving host.** A `pip install` that compiles is not
   a background activity. One fleet's own frontend build script already
   records this conclusion for the frontend; this repo is the same
   conclusion for the backends.
3. **Reproducibility.** `python:3.12-slim` is a moving tag. It changed Debian
   release under the fleets once already — which is why one fleet's CDN
   service names `libvips42t64` (trixie) while its siblings still say
   `python:3.12-slim`.
   An image whose base can change without a commit is an image that can break
   without a change.

## The images

| image | FROM | adds | who needs it |
|---|---|---|---|
| `python-base` | `python:3.12-slim-trixie` | postgresql-client, curl, git; non-root `stapel` uid 10001 with a writable venv at `/opt/venv`; `stapel-healthcheck`; the shared wheel set | every Django/DRF service — 17/17 measured |
| `media-base` | `python-base` | ffmpeg + ffprobe, libvips42t64, the two libheif codec plugins, `pyvips` | anything that decodes images or normalises audio: the CDN services of both fleets, and the recordings service |
| `ml-base` | `media-base` | CPU `torch` + `torchaudio`, `HF_HOME=/data` | one service: the meetings fleet's diarization service |
| `node-build` | `node:22-bookworm-slim` | git, corepack | storefront builds and the frontend gate images |
| `stapel-runtime` | `media-base` | the catalog's pinned stapel closure (every composite's requirements), `/etc/stapel-runtime/manifest.json`, `stapel-runtime-check` | the backend of a project generated with `stapel-create-project --image-base fleet` |

The wheel set and the survey behind it are in
[`images/python-base/requirements-base.txt`](images/python-base/requirements-base.txt);
every line states the share of the 17-service estate that reaches it. Each
image's Dockerfile states, in its header, which services need it and what was
deliberately left out.

## Using one

```dockerfile
FROM ghcr.io/usestapel/stapel-images/python-base:20260913-a1b2c3d

COPY svc-profiles/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY svc-profiles .
ENV DJANGO_SETTINGS_MODULE=config.settings.prod
CMD ["gunicorn", "config.wsgi:application", "--bind", "0.0.0.0:8000"]
```

That is the whole service Dockerfile. No `apt-get`, no builder stage, no
compiler.

Three things to know before you do it:

- **Pin the date-sha, not the moving major.** `:1` moves; `:20260913-a1b2c3d`
  names a commit and a build. The moving tag exists for `--cache-from` and for
  reading what "current" is.
- **The image runs as `stapel` (uid 10001).** `pip install` works unprivileged
  because the venv belongs to that user. A service that genuinely needs root
  writes `USER root` itself — and now has to say so, which was the point.
- **`COPY` without `--chown` lands as root:root.** Readable by the app;
  not writable. If your service writes into its own source tree (collectstatic
  into `/app/static`, say), use `COPY --chown=stapel:stapel`.

### Healthcheck

```yaml
healthcheck:
  test: ["CMD", "stapel-healthcheck", "/auth/api/health/"]
```

replaces the inline `python3 -c 'import urllib.request; ...'` both fleets
write by hand today. A non-2xx is a failure, which the inline form does not
reliably give you.

### Metrics that add up across workers

The image's `ENTRYPOINT` is `stapel-entrypoint`. It does one thing and then
`exec "$@"`: if `PROMETHEUS_MULTIPROC_DIR` is set, it creates that directory
and removes the previous run's `.db` files. With the variable unset it does
nothing at all, so a service that has not adopted this is unaffected. (A
child image or a compose file that sets its own `entrypoint:` overrides it,
as always.)

Why it matters: a container running `gunicorn --workers 2` keeps a
`prometheus_client` registry **per worker**, and a scrape reaches whichever
one the socket picked. Measured on a fleet host — a gauge set in one worker
returned empty on an instant query while a twenty-minute range showed it.
`prometheus_client`'s multiprocess mode fixes that, and needs three things:

```yaml
services:
  svc-x:
    environment:
      PROMETHEUS_MULTIPROC_DIR: /dev/shm/prometheus   # per container, tmpfs
    command: >
      gunicorn config.wsgi:application -c /etc/stapel/gunicorn.conf.py
      --bind 0.0.0.0:8000 --workers 2
```

- **the variable, in the environment** — `prometheus_client` picks its value
  class at import time, so setting it from Python is too late;
- **a directory that is per container, on tmpfs, and empty at start** —
  `/dev/shm` is already a tmpfs inside every container, so a subdirectory of
  it needs no mount; an explicit `tmpfs: ["/run/prometheus"]` works just as
  well. Never a named volume or a shared host path: the files are named by
  pid, and a restarted container reuses small pids, so a leftover file is
  adopted by an unrelated new worker. The entrypoint's wipe is what makes
  that unrepresentable;
- **`-c /etc/stapel/gunicorn.conf.py`** — the two hooks a command line cannot
  express: `on_starting` (prepare the directory before the first fork) and
  `child_exit` (retire a dead worker's live-mode gauges, so a flag it raised
  cannot outlive it). The file sets no `workers`, no `bind` and no `timeout`;
  everything on the command line still wins. A service with its own gunicorn
  config imports the two names from
  `stapel_core.observability.gunicorn` instead.

A Celery container needs the variable and the tmpfs directory too, and
nothing else: `stapel_core.observability.celery` retires a finishing prefork
child on `worker_process_shutdown` with no per-service code. A worker on
`--pool=solo` is single-process and needs none of this.

Check `stapel_core.observability.W006` fires at boot when a container forks
workers and the variable is missing, and
`stapel_metrics_multiprocess` on `/api/metrics/` reports 1 when the scrape
aggregates every worker and 0 when it is one process's memory.

## Generated projects: stapel-runtime and one base date per host

`stapel-create-project --image-base fleet` writes a backend Dockerfile
`FROM stapel-runtime:<tag>` whose `pip install -r requirements.txt` installs
nothing when the project's pins match the runtime's manifest, and a frontend
built on `node-build:<tag>` whose shipped stage is a pinned alpine holding
only `dist/`. The ~1.2 GB closure is then stored once per host, not once per
preview image.

The contract, and where each line is checked:

- **One base date per host.** Every image a host runs is FROM one tag of one
  pipeline here. A pipeline gives all its images one `IMAGE_TAG`; the
  scaffold writes one tag into every Dockerfile; `stapel-image-lint --preview
  --base-tag <host tag>` (IMG005) refuses a project on another date or on
  two dates.
- **The project's requirements are a subset of the runtime.** The
  stapel-runtime smoke runs `stapel-runtime-check` on every composite's
  requirements (0 to install, or no push). `stapel-runtime-check
  requirements.txt` inside the image answers it for any project.
- **The project layer is thin.** `scaffold-thin` builds each composite on
  the pipeline's own tag: backend unique layers ≤ 300 MB, dry-run 0, no
  `node_modules` in the export image. `scaffold-upstream-guard` proves the
  public-image path still builds.
- **The catalog moving ahead is red.** On the weekly schedule
  `catalog-drift` emits the composites from the newest stapel-tools on PyPI
  and checks them inside the new runtime; red means bump `STAPEL_TOOLS_REF`
  in `.gitlab-ci.yml` and `.github/workflows/build.yml` (the two places the closure's source is named).

### Moving the closure: the order in a release train

Two values point at each other: `STAPEL_TOOLS_REF` here names the stapel-tools
commit whose catalog stapel-runtime carries, and stapel-tools'
`FLEET_IMAGE_TAG` (`stapel_tools/runtime_image.py`) names the stapel-images
tag a scaffold writes into a generated project. Neither can name the other's
future, so they move in this order, and at no step does a published artifact
point at something that does not exist:

1. **stapel-tools release N** (whatever moved the registry pins) is on PyPI.
   Its `FLEET_IMAGE_TAG` still names the previous images tag; a project it
   scaffolds builds on the old runtime and installs the moved pins as a thin
   delta. Nothing breaks, the layer is just not thin.
2. **stapel-images:** set `STAPEL_TOOLS_REF` to `git rev-parse 'vN^{commit}'`
   (a released tag's commit, never an unreleased main) and push to `main`.
   The pipeline publishes tag T, whose runtime carries release N's closure.
   Add the VERSIONS rows.
3. **stapel-tools patch N+1:** only `FLEET_IMAGE_TAG = T` (and its comment and
   CHANGELOG line). Its catalog is release N's, byte for byte, so T's runtime
   is exactly its closure and `catalog-drift` stays green with N+1 as the
   newest on PyPI. A patch that also moves a registry pin restarts the train
   at step 2.
4. **Consumers** (Studio's `SCAFFOLD_FLEET_TAG` and its own Dockerfiles, one
   date per host) move to T, and their stapel-tools floor to N+1.

## Tags

`<name>:<YYYYMMDD>-<short sha>` — immutable, one per build.
`<name>:<major>` — moving, currently `1`.

Both are **multi-arch indexes** (`linux/amd64` + `linux/arm64`) from the
tag `20261113-7c112353` on: an x86_64 stand pulls the amd64 image, an
Apple-silicon workstation pulls the arm64 one, from the same tag, with no
`--platform` anywhere. Pin exactly as before. Tags from earlier pipelines are
amd64-only and stay that way.

`<name>:<YYYYMMDD>-<short sha>-amd64` / `-arm64` — the per-architecture
halves an index is assembled from. They exist because the index needs them;
do not pin them.

Every pushed tag gets a line in [VERSIONS.md](VERSIONS.md).

## Building

CI does it — GitHub Actions (`.github/workflows/build.yml`, canonical, pushes to ghcr) and GitLab CI (`.gitlab-ci.yml`, mirror registry): on push to `main`, on merge requests (both architectures built
and smoked, never pushed), and on a schedule. The schedule is the reason this repo exists as
much as the layers are — a weekly rebuild with nothing changed is how a CVE
fixed in Debian or in a pinned wheel reaches seventeen services without
seventeen commits. Configure it under **Settings → CI/CD → Schedules**.

Every image is built **twice, natively**: once on GitLab's hosted amd64
runner and once on its hosted arm64 runner (`saas-linux-small-*`; the larger
arm64 sizes are Premium-only). There is no QEMU: emulating a `pip install`
and a torch matmul would turn minutes into tens of minutes on every weekly
rebuild, and `ci/build.sh` refuses to run on a daemon of the wrong
architecture. Each half is built, smoked on its own architecture and pushed
as `<tag>-<arch>`; then one manifest job per image assembles the index,
checks it lists both platforms, and only then writes the dated tag and,
last, the moving one. If either architecture fails, nothing a consumer pins
moves.

Every build **smokes, then pushes** — in that order. The smoke is
not `docker run true`: `python-base` imports `stapel_core`, `psycopg`, `nats`,
`confluent_kafka` and `prometheus_client`, runs `gunicorn --version`, and
asserts it is not uid 0. `media-base` runs `ffmpeg -version`, imports `pyvips`
and **fails if libvips has no HEIC loader**. `ml-base` does not merely import
torch — it multiplies two matrices, because an import proves the wheel
unpacked and nothing else. An image that cannot do what it claims never
reaches the registry.

The smoke scripts live next to the Dockerfiles (`images/<name>/smoke.sh`)
and `ci/build.sh` runs them, so the same commands run on a merge request, on
`main` and on your machine. Locally, natively on whatever your daemon is:

```sh
REGISTRY_PREFIX=local IMAGE_TAG=dev MAJOR=1 ARCH=arm64 PUSH=no \
STAPEL_TOOLS_REF=<the value in .gitlab-ci.yml> \
  ./ci/build.sh python-base media-base stapel-runtime ml-base node-build
```

or one image by hand:

```sh
DOCKER_BUILDKIT=1 docker build -f images/python-base/Dockerfile -t python-base:dev .
```

The build context is the repo root for every image — that is why the
Dockerfiles say `COPY images/<name>/...`.

## Migrating a service

Replace the `FROM` line and delete the `apt-get`/compiler steps the base now
provides. The one behavioural change is that the image runs as non-root
`stapel` (uid 10001); a service that needs root says `USER root` itself.
Install your own requirements with `pip install --no-deps` when they are a
subset of the runtime closure, so the base's pins are not re-resolved.
