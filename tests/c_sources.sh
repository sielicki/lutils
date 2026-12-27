#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Exercise the exported C files in an empty directory without a Lean frontend.
set -eu
export LC_ALL=C
mode=$1
shift

case "$mode" in
    compile)
        # The archive may contain many entry points with common dependencies.
        # Compile each translation unit once, preserving its relative path.
        if [ "$#" = 0 ]; then
            set -- commands/*.rsp
        fi
        sort -u "$@" > objects.list
        while IFS= read -r obj; do
            src=${obj%.o}.c
            "${CC:-cc}" -Iinclude -std=gnu11 -DNDEBUG -fPIC -Werror=implicit-function-declaration \
                -c "$src" -o "$obj"
        done < objects.list
        echo "Compiled $(wc -l < objects.list) C files for $(uname -s) with ${CC:-cc}"
        ;;
    link)
        # leanc supplies the *target* library paths and system link flags.
        mkdir -p bin
        for manifest in commands/*.rsp; do
            name=${manifest##*/}
            "${LEANC:-leanc}" -leanshared "@$manifest" -o "bin/${name%.rsp}"
        done
        echo "Linked $(ls bin | wc -l) commands on $(uname -sm)"

        # Cover each kind of dependency in the exported graph. Include the
        # special '[' entry point and a command with no native bindings.
        bin/true
        bin/\[ -f lean-version ']'
        bin/sleep 0
        printf 'one two\n' > input
        test "$(bin/wc -w < input)" -eq 2
        bin/cat input > copy
        cmp input copy
        bin/tar -cf sample.tar input
        bin/tar -xOf sample.tar input > extracted
        cmp input extracted
        echo "Passed entry points, ParseIt, Unicode, POSIX and tar checks"
        ;;
    *) exit 2 ;;
esac
