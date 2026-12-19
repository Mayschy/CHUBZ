#!/bin/sh
# After the fast suite, pass the matching native export (or the .pck from
# tools/export_check.sh, run on GODOT_BIN) as the first argument.
# No tags are created.
set -eu
suite=tag
. "$(dirname "$0")/check_suite.sh"
