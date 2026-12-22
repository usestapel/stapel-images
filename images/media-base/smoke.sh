# media-base smoke — run inside the image by ci/build.sh (`sh -s`).
#
# ffmpeg AND ffprobe: the recordings pipeline shells out to both, and a
# Debian package split has separated them before. Each version is captured
# before it is printed, so a failing binary fails the smoke instead of being
# hidden behind `| head`.
set -eu
v=$(ffmpeg -version); echo "$v" | head -1
v=$(ffprobe -version); echo "$v" | head -1
python -c "import pyvips; print('pyvips', pyvips.__version__, 'libvips', pyvips.version(0), pyvips.version(1), pyvips.version(2))"
python -c "import pyvips,sys; t=pyvips.type_find('VipsOperation','heifload'); print('heifload gtype', t); sys.exit(0 if t else 'libvips has no HEIC loader — the libheif plugins did not land')"
python -c "import stapel_core; print('inherited python-base ok')"
