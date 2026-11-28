#!/bin/sh
# Prints the section of CHANGELOG.md for a version.
# Usage: tools/release-notes.sh 0.1.0-beta.1
# SPDX-License-Identifier: AGPL-3.0-or-later
awk -v v="$1" '
    /^## / { on = (index($0, "## " v " ") == 1 || $0 == "## " v) }
    on && !/^## / { print }
' "$(dirname "$0")/../CHANGELOG.md"
