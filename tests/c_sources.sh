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
            test -f LICENSE.unicode
            test ! -d UnicodeBasic
            test ! -d ir/UnicodeBasic
            grep -Fxq 'ir/Lutils/Wc/ZeroWidth.o' commands/wc.rsp
            # A per-command C++ binding must stay out of unrelated links.
            for binding in readahead:Readahead time:Time dnsdomainname:Dnsdomainname; do
                grep -Fxq "native/commands/${binding#*:}.cpp.o" "commands/${binding%:*}.rsp"
            done
            for applet in pipe_progress awk grep sed cp dd; do
                grep -Fxq 'native/pipe_reader.cpp.o' "commands/$applet.rsp"
            done
            # The exported command graph must mirror the native links.
            test "$(grep '^native/' commands/cat.rsp)" = native/filesystem.cpp.o
            grep -Fxq 'native/tar_extract.cpp.o' commands/unzip.rsp
            if grep -Fq 'native/tar_attributes.cpp.o' commands/unzip.rsp; then
                echo "tar creation binding leaked into unzip" >&2
                exit 1
            fi
        fi
        # Reverse order puts native/ ahead of ir/ to expose porting errors
        # early. Response files contain one whitespace-free path per line.
        sort -ru "$@" > objects.list
        # A separate Linux startup module, never part of an applet's link.
        if [ "$(uname -s)" = Linux ] && [ -f commands/stdbuf.map ]; then
            printf '%s\n' native/stdbuf.cpp.o ir/Lutils/Stdbuf/Hook.o >> objects.list
        fi
        if grep -q '\.cpp\.o$' objects.list; then
            for dialect in c++26 c++2c c++23 c++2b; do
                if "${CXX:-c++}" "-std=$dialect" -x c++ -E /dev/null >/dev/null 2>&1; then
                    export CXX_STD="-std=$dialect"
                    break
                fi
            done
            echo "Compiling C++ with ${CXX:-c++} ${CXX_STD:?C++23 or newer required}"
        fi
        xargs -P 3 -n 8 sh -ec '
            for obj do
                case "$obj" in
                    *.cpp.o)
                        set -- "${CXX:-c++}" "$CXX_STD" -fno-exceptions -fno-rtti "${obj%.o}" ;;
                    *)
                        set -- "${CC:-cc}" -std=gnu11 -Werror=implicit-function-declaration "${obj%.o}.c" ;;
                esac
                case "$obj" in
                    native/stdbuf.cpp.o|ir/Lutils/Stdbuf/Hook.o) set -- "$@" -fPIC -O2 ;;
                esac
                "$@" -Iinclude -DNDEBUG -ffunction-sections -fdata-sections \
                    -c -o "$obj" || exit 255
            done
        ' compile < objects.list
        echo "Compiled $(wc -l < objects.list) translation units for $(uname -s) with ${CC:-cc}"
        ;;
    link)
        mkdir -p bin
        target=$(uname -s)
        if [ "$target" = Linux ]; then
            mkdir -p bin/lib
            "${CC:-cc}" -shared -Wl,--gc-sections,-z,defs,-z,now,-z,relro \
                -Wl,--version-script=commands/stdbuf.map -o bin/lib/lutils-stdbuf.so \
                native/stdbuf.cpp.o ir/Lutils/Stdbuf/Hook.o
        fi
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
        if [ "$target" = Linux ]; then
            bin/stdbuf -o0 bin/true
        fi
        bin/\[ -f lean-version ']'
        bin/sleep 0
        printf 'one two\n' > input
        test "$(bin/wc -w < input)" -eq 2
        # One letter, a nonspacing mark, an enclosing mark, a joiner and a wide scalar.
        test "$(printf 'e\314\201\342\203\235\342\200\215\347\225\214\n' | LC_ALL=C.UTF-8 bin/wc -L)" -eq 3
        bin/cat input > copy
        cmp input copy
        bin/tar -cf sample.tar input
        bin/tar -xOf sample.tar input > extracted
        cmp input extracted
        echo "Passed entry points, ParseIt, Unicode, POSIX and tar checks"
        ;;
    *) exit 2 ;;
esac
