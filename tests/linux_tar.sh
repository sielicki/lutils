#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
export LC_ALL=C
archive=$1
hook=$2
shift 2
bytes=$(stat -Lc %s "$archive")
echo "Compressed release archive has $bytes bytes"
# A runfiles symlink is far smaller than even one compressed command.
test "$bytes" -gt 1048576
test "$bytes" -lt 2147483648
# Compare each file while streaming. Avoid another multi-gigabyte extraction.
export ROOT=$PWD HOOK=$hook BIN=$(dirname "$1")
tar --zstd -xf "$archive" --to-command='
    file=${TAR_FILENAME#./}
    case "$file" in
        usr/libexec/lutils/lib/lutils-stdbuf.so) src=$HOOK ;;
        usr/libexec/lutils/*) src=$BIN/${file##*/} ;;
        usr/share/licenses/lutils/LICENSE*) src=${file##*/} ;;
        *) exit 1 ;;
    esac
    cmp "$ROOT/$src" - || exit 1
    echo "$file"
' > "$TEST_TMPDIR/files"
{
    printf 'usr/libexec/lutils/%s\n' "${@##*/}"
    printf '%s\n' usr/libexec/lutils/lib/lutils-stdbuf.so usr/share/licenses/lutils/{LICENSE,LICENSE.unicode}
} | sort | diff -u - <(sort "$TEST_TMPDIR/files")
