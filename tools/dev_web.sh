#!/bin/sh
# Try the browser version on this computer: export the game, then run the
# multiplayer server from ../seaotter-server, which hands the game out and is
# its own sea (the page joins the server it came from, not the public one).
# Open http://localhost:8090/ ; Ctrl+C stops it. Run again after changes.
# Usage: tools/dev_web.sh [port]   (Needs Godot with Web templates and cargo.)
set -eu
cd "$(dirname "$0")/.."
port=${1:-8090}
godot=${GODOT:-/Volumes/SSD/Applications/Godot.app/Contents/MacOS/Godot}
server=$(cd ../seaotter-server && pwd)
command -v cargo >/dev/null || PATH=/Volumes/SSD/Dev/Rust/cargo/bin:$HOME/.cargo/bin:$PATH
out=$PWD/build/web
# Names and friends of this test sea, away from the real ones.
data=$PWD/build/data
mkdir -p "$out" "$data"
rm -f "$out"/index.*
"$godot" --headless --path . --export-release Web "$out/index.html"
test -s "$out/index.wasm" || { echo "export failed" >&2; exit 1; }
cp assets/web/loading.mp4 assets/web/loading.jpg "$out/"
cp assets/web/godot.png "$out/"
(cd "$server" && cargo build --release --quiet)
echo "open http://localhost:$port/"
cd "$server"
LISTEN=127.0.0.1:$port WEB="$out" DATA="$data" exec ./target/release/seaotter-server
