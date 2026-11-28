#!/bin/sh
# Builds Outliner for a browser into dist/web.
#
# Usage: tools/build-web.sh ?folder of the web build of ztk?
# With no folder, the script builds the pinned ztk with `zig build wasm`.
# SPDX-License-Identifier: AGPL-3.0-or-later
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
ztkweb=$1
if [ -z "$ztkweb" ]; then
    set -- $(grep '^ztk ' deps.lock)
    if [ ! -d .deps/ztk/.git ]; then mkdir -p .deps; git clone -q "$2" .deps/ztk; fi
    git -C .deps/ztk fetch -q origin "$3" 2>/dev/null || git -C .deps/ztk fetch -q origin
    git -C .deps/ztk checkout -q "$3"
    (cd .deps/ztk && zig build wasm ${ZIG_JOBS:+-j$ZIG_JOBS})
    ztkweb="$root/.deps/ztk/zig-out/web"
fi
out=dist/web
rm -rf "$out"
mkdir -p "$out"
cp "$ztkweb/ztk.wasm" "$ztkweb/ztk.js" "$ztkweb/webgpu.js" "$out/"
cp web/index.html assets/icon.png "$out/"
touch "$out/.nojekyll"
# One script with each file of the app.
{
    echo "set ::ol_web 1"
    for f in lib/webshim lib/fmt lib/block lib/date lib/edn lib/graph lib/outline lib/query lib/datalog \
        lib/export lib/sha256 lib/plugin lib/task ui/theme ui/view ui/edit ui/popup ui/app \
        ui/graphview ui/dialogs; do
        cat "src/$f.tcl"
        echo
    done
    cat src/main.tcl
} > "$out/app.tcl"
# The demo graph as one JSON object of path to text.
python3 -I - "$root/web/demo-graph" "$out/demo.json" <<'PY'
import json, os, sys
src, dst = sys.argv[1], sys.argv[2]
files = {}
for base, dirs, names in os.walk(src):
    for n in sorted(names):
        p = os.path.join(base, n)
        files[os.path.relpath(p, src).replace(os.sep, "/")] = open(p, encoding="utf-8").read()
json.dump(files, open(dst, "w", encoding="utf-8"), ensure_ascii=False)
PY
for f in ztk.wasm app.tcl; do
    gzip -9 -k -c "$out/$f" > "/tmp/outliner-$f.gz"
    echo "$f: $(wc -c < "$out/$f") bytes, gzip $(wc -c < "/tmp/outliner-$f.gz") bytes$(command -v brotli >/dev/null && echo ", brotli $(brotli -q 11 -c "$out/$f" | wc -c) bytes")"
done
echo "$out"
