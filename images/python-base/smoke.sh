# python-base smoke — run inside the image by ci/build.sh (`sh -s`).
#
# Four claims, and each one is a thing that has actually been wrong in a base
# image somewhere: the framework imports, the database driver's bundled libpq
# loads, both bus transports are present, and the image is not running as
# root.
set -eu
python -c "import stapel_core, psycopg, django, rest_framework; print('stapel_core', stapel_core.__version__ if hasattr(stapel_core,'__version__') else 'ok'); print('django', django.get_version())"
python -c "import nats, confluent_kafka, prometheus_client; print('bus + metrics ok')"
gunicorn --version
uvicorn --version
command -v stapel-healthcheck
command -v stapel-entrypoint
python -c "import stapel_core.observability.gunicorn as g; print('gunicorn hooks', g.on_starting.__name__, g.child_exit.__name__)"
python /etc/stapel/gunicorn.conf.py
echo "the default gunicorn config imports"
mkdir -p /tmp/prom
: > /tmp/prom/counter_9.db
PROMETHEUS_MULTIPROC_DIR=/tmp/prom stapel-entrypoint sh -c '[ ! -e /tmp/prom/counter_9.db ] && echo "entrypoint wiped the previous run'"'"'s metric files"'
: > /tmp/prom/counter_9.db
stapel-entrypoint sh -c '[ -e /tmp/prom/counter_9.db ] && echo "entrypoint touches nothing when the variable is unset"'
[ "$(id -u)" != "0" ]
echo "uid $(id -u) — not root"
[ "$(stat -c %u /app/staticfiles)" = "$(id -u)" ]
[ "$(stat -c %u /app/media)" = "$(id -u)" ]
[ "$(stat -c %u /app/var)" = "$(id -u)" ]
echo "volume mount points /app/staticfiles /app/media /app/var owned by uid $(id -u)"
