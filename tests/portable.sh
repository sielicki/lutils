#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Compare common operations using the system utilities on this host.
set -eu
export LC_ALL=C
bin=${1:-bazel-bin/bin}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

compare() {
    cmd=$1
    shift
    command "$cmd" "$@" < "$tmp/input" > "$tmp/ref"
    "$bin/$cmd" "$@" < "$tmp/input" > "$tmp/result"
    cmp "$tmp/ref" "$tmp/result"
    echo "Passed $cmd"
}

printf 'pear\napple\napple\nlast line\n' > "$tmp/input"
compare basename "$tmp/input" put
compare dirname "$tmp/input"
compare head -n 2
compare tail -n 1
compare sort
compare uniq -d
compare cut -c 1-3
compare tr a-z A-Z
compare printf '%s=%d\n' number 42
"$bin/true"
rc=0
"$bin/false" || rc=$?
test "$rc" = 1

printf '\000\001hello\377\n' > "$tmp/input"
compare cat "$tmp/input"
for cmd in base32 base64; do
    "$bin/$cmd" "$tmp/input" > "$tmp/encoded"
    "$bin/$cmd" -d "$tmp/encoded" > "$tmp/decoded"
    cmp "$tmp/input" "$tmp/decoded"
done
"$bin/cp" -p "$tmp/input" "$tmp/copy"
cmp "$tmp/input" "$tmp/copy"
"$bin/touch" -r "$tmp/input" "$tmp/stamp"
test -f "$tmp/stamp"
test ! "$tmp/input" -nt "$tmp/stamp"
test ! "$tmp/stamp" -nt "$tmp/input"
"$bin/sync" -d "$tmp/copy"
echo "Passed exit status, binary round trips, copy, timestamps and data sync"
