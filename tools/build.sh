#!/bin/sh
# Builds Outliner: one program file for each target, in dist/.
#
# Usage: tools/build.sh ?target ...?
#   target: x86_64-linux, aarch64-linux, x86_64-macos, aarch64-macos,
#           x86_64-windows (default: this computer)
#
# The script builds the pinned ztk (deps.lock) in .deps/ztk, and then
# bundles the scripts of src/ with it. ZTK=path uses a ztk program that
# exists, for a build for this computer.
# SPDX-License-Identifier: AGPL-3.0-or-later
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
version=$(sed -n 's/^    variable version \(.*\)$/\1/p' src/main.tcl)
allow=file,channels,clock,random,interp,package,env,event
mkdir -p dist

fetch_ztk() {
    set -- $(grep '^ztk ' deps.lock)
    url=$2; pin=$3
    if [ ! -d .deps/ztk/.git ]; then
        mkdir -p .deps
        git clone -q "$url" .deps/ztk
    fi
    git -C .deps/ztk fetch -q origin "$pin" 2>/dev/null || git -C .deps/ztk fetch -q origin
    git -C .deps/ztk checkout -q "$pin"
}

if [ -z "$ZTK" ]; then
    fetch_ztk
    if [ $# -eq 0 ]; then
        (cd .deps/ztk && zig build -Doptimize=ReleaseFast ${ZIG_JOBS:+-j$ZIG_JOBS})
    else
        list=$(echo "$*" | tr ' ' ',')
        (cd .deps/ztk && zig build -Doptimize=ReleaseFast ${ZIG_JOBS:+-j$ZIG_JOBS} && \
            zig build runtimes -Doptimize=ReleaseFast -Druntime-targets="$list" ${ZIG_JOBS:+-j$ZIG_JOBS})
    fi
    ZTK="$root/.deps/ztk/zig-out/bin/ztk"
fi

files="src/main.tcl src/lib src/ui"
if [ $# -eq 0 ]; then
    "$ZTK" bundle -o dist/outliner --name Outliner --version "$version" --allow "$allow" \
        --desktop --icon assets/icon.png $files
    echo "dist/outliner"
    exit 0
fi
for target in "$@"; do
    case "$target" in
    *-windows)
        "$ZTK" bundle -o "dist/outliner-$target.exe" --target "$target" --name Outliner \
            --version "$version" --allow "$allow" --icon assets/icon.png $files ;;
    *-macos)
        rm -rf "dist/$target"
        mkdir -p "dist/$target"
        "$ZTK" bundle -o "dist/$target/Outliner.app" --target "$target" --name Outliner \
            --id org.beetlebug.outliner --version "$version" --allow "$allow" \
            --icon assets/icon-1024.png --no-sign $files ;;
    *)
        "$ZTK" bundle -o "dist/outliner-$target" --target "$target" --name Outliner \
            --version "$version" --allow "$allow" $files ;;
    esac
    echo "built $target"
done
