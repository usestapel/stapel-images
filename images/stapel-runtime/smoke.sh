# stapel-runtime smoke — run inside the image by ci/build.sh (`sh -s`).
#
# The dry-run is the claim: every composite's requirements, exactly as the
# scaffold writes them, install NOTHING on top of this image.
set -eu
python -c "import stapel_core, pyvips, django; print('stapel_core', stapel_core.__version__, 'django', django.get_version(), 'pyvips', pyvips.__version__)"
stapel-runtime-check /etc/stapel-runtime/composites/*.txt
python -c "import json; m=json.load(open('/etc/stapel-runtime/manifest.json')); print('manifest', m['tag'], 'stapel-tools', m['stapel_tools'], len(m['distributions']), 'distributions')"
[ "$(id -u)" != "0" ]
echo "uid $(id -u) — not root"
