#!/bin/sh
# Export the game for browsers and put it on the server machine, where the
# multiplayer server hands it out at https://seaotter.dingchoworld.com/.
# Usage: tools/deploy_web.sh [ssh host]   (default: server)
# Needs: Godot with the Web export templates, brotli, rsync.
set -eu
cd "$(dirname "$0")/.."
host=${1:-server}
godot=${GODOT:-/Volumes/SSD/Applications/Godot.app/Contents/MacOS/Godot}
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

"$godot" --headless --path . --export-release Web "$out/index.html"
test -s "$out/index.wasm" || { echo "export failed" >&2; exit 1; }
# The loading page shows these (export preset "Web", html/head_include).
cp assets/web/loading.mp4 assets/web/loading.jpg "$out/"
cp assets/web/godot.png "$out/"
# Smaller downloads: the server sends these to browsers that take them.
for f in "$out"/*.wasm "$out"/*.pck "$out"/*.js "$out"/*.html; do
	brotli -q 9 -k -f "$f"
	gzip -9 -k -f "$f"
done
ssh "$host" "mkdir -p apps/seaotter-server/web"
rsync -a --delete --chmod=Fa+r,Da+rx "$out/" "$host:apps/seaotter-server/web/"
echo "sent; open https://seaotter.dingchoworld.com/"
