#!/bin/sh
# Write the tables in nav/uniclass.cbang again, from this machine's glibc.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
to=$here/../../changeable/nav/uniclass.cbang
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cc -w -o "$work/uniclass" "$here/uniclass.c"
"$work/uniclass" | sed 's/RX_[a-z]*/\U&/' >"$work/tables"
{ sed '/^        case RX_/,$d' "$to"; cat "$work/tables"; printf '        default:\n    }\n}\n'; } >"$work/new"
cp "$work/new" "$to"
