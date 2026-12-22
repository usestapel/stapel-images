"""The default gunicorn config for a Stapel service: /etc/stapel/gunicorn.conf.py

    CMD ["gunicorn", "config.wsgi:application", \
         "-c", "/etc/stapel/gunicorn.conf.py", "--bind", "0.0.0.0:8000"]

Everything on the command line still wins — this file sets no `workers`, no
`bind`, no `timeout`. It exists for the two hooks a service CANNOT express on
a command line, and that a multi-worker deployment is wrong without:

``on_starting``
    Runs once in the master before any worker forks: prepare (and empty) the
    ``PROMETHEUS_MULTIPROC_DIR``. The entrypoint has already done this for
    the container; doing it here too covers a gunicorn started some other way
    — and it is idempotent.

``child_exit``
    Runs in the master whenever a worker dies — a crash, a timeout kill, an
    ordinary ``--max-requests`` recycle. It retires that worker's live-mode
    gauge files. Without it a flag a worker last set to 1 outlives the worker
    and the alert over it can never clear.

Both come from ``stapel_core.observability.gunicorn`` — the mechanism lives in
the library that owns the metrics, not in a shell script in an image, so a
service that pins its own gunicorn config gets the same behaviour by
importing the two names.

With ``PROMETHEUS_MULTIPROC_DIR`` unset both hooks return immediately, so a
single-worker service pays nothing for naming this file.

A core too old to carry the module leaves the hooks undefined rather than
failing to start: gunicorn imports this file, and an ImportError here would
be a service that does not boot because of a metrics detail.
"""
try:
    from stapel_core.observability.gunicorn import (  # noqa: F401
        child_exit,
        on_starting,
    )
except Exception as _exc:  # pragma: no cover - an older stapel-core
    import sys

    print(
        "stapel-gunicorn.conf: stapel_core.observability.gunicorn is not "
        f"available ({_exc}); multiprocess metrics hooks are not installed. "
        "Upgrade to stapel-core>=0.88.0 if this service runs several workers.",
        file=sys.stderr,
    )
