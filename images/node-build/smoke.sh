# node-build smoke — run inside the image by ci/build.sh (`sh -s`).
set -eu
node --version
npm --version
corepack --version
git --version
[ "$(id -u)" != "0" ]
echo "uid $(id -u) — not root"
