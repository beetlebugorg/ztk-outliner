#!/bin/sh
# Runs one editor test in the app with no display.
# Usage: tools/uitest.sh tests/ui-edit.tcl ?ztk?
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
ztk=${2:-${ZTK:-ztk}}
g="$root/.tmp/ui-graph"
rm -rf "$g" "$root/.tmp/home"
mkdir -p "$root/.tmp"
cp -r "$root/tests/graph" "$g"
OUTLINER_HOME="$root/.tmp/home" ZTK_NO_ANIMATION=1 "$ztk" --headless ${ZTK_SCALE:+--scale $ZTK_SCALE} --allow clock,random,interp,package,env,event \
    "$root/src/main.tcl" --run "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")" "$g"
