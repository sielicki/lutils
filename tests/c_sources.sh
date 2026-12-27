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
        # Reverse order puts native/ ahead of ir/ to expose porting errors
        # early. Response files contain one whitespace-free path per line.
        sort -ru "$@" > objects.list
        xargs -P 3 -n 8 sh -ec '
            for obj do
                "${CC:-cc}" -Iinclude -std=gnu11 -DNDEBUG -Werror=implicit-function-declaration \
                    -ffunction-sections -fdata-sections \
                    -c "${obj%.o}.c" -o "$obj" || exit 255
            done
        ' compile < objects.list
        echo "Compiled $(wc -l < objects.list) C files for $(uname -s) with ${CC:-cc}"
        ;;
    link)
        mkdir -p bin
        target=$(uname -s)
        for manifest in commands/*.rsp; do
            name=${manifest##*/}
            if [ "$target" = FreeBSD ]; then
                # Match the port's static runtime and library configuration.
                # LEAN_SYSROOT avoids looking up leanc through /proc/self/exe.
                LEAN_CC=/usr/bin/cc leanc "@$manifest" -o "bin/${name%.rsp}" \
                    -L/usr/local/lib -Wl,--gc-sections
            else
                "${CC:-cc}" "@$manifest" -o "bin/${name%.rsp}" -L"$LEAN_SYSROOT/lib/lean" \
                    -lInit_shared -lleanshared_3 -lleanshared_2 -lleanshared_1 -lleanshared -lm -pthread
            fi
        done
        echo "Linked $(ls bin | wc -l) commands on $(uname -sm)"

        # Cover each kind of dependency in the exported graph. Include the
        # special '[' entry point and a command with no native bindings.
        set -x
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
