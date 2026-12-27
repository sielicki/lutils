<!-- SPDX-License-Identifier: Apache-2.0 -->
# Building from Lean-generated C

Run `bazel build //:c_sources` on a supported build host. Extract
`bazel-bin/c_sources.tar.gz` in an empty directory. The archive contains
the generated C, native bindings, a `lean-version` file and one linker
response file per command. Exporting the archive runs the Lean frontend
without compiling host objects or linking host executables.

For example, to build just `cat` on a machine with a matching Lean SDK,
run these commands in the extracted directory. With FreeBSD's `lean4`
package, first run `export LEAN_SYSROOT=/usr/local` so `leanc` can find
the SDK without a mounted procfs.

```sh
while IFS= read -r obj; do
    case "$obj" in
        native/*) LEAN_CC=/usr/bin/cc leanc -O2 -DNDEBUG -c "${obj%.o}.c" -o "$obj" ;;
        *) leanc -O2 -DNDEBUG -c "${obj%.o}.c" -o "$obj" ;;
    esac
done < commands/cat.rsp
case "$(uname -s)" in
    FreeBSD) LEAN_CC=/usr/bin/cc leanc @commands/cat.rsp -L/usr/local/lib -o cat ;;
    *) leanc @commands/cat.rsp -o cat ;;
esac
printf 'hello\n' | ./cat
```

The POSIX bindings require system headers. Tar and some other commands use a system C++
compiler. Bazel selects C++26 (including its draft spelling) when available
and supports C++23 for older systems. Keep the bindings compatible with
both versions. Exceptions and RTTI are disabled. The final link uses the
existing Lean runtime and requires no additional C++ library. The example uses
`LEAN_CC=/usr/bin/cc` for these files and the SDK’s default linker
settings for the last step.

## Command-specific bindings

Put the C++ binding for `Lutils/Name/Main.lean` in `native/commands/Name.cpp`.
The Bazel rules add the native object to this Lean module and include its
sources only in exports that depend on the module. The common headers
`../fd.hpp` and `../ffi.hpp` provide checked descriptor ownership and Lean
I/O results. Mark C entry points `extern "C"` and `noexcept`. See
[`readahead`](../native/commands/Readahead.cpp) for a Linux-only syscall.

## Cross-compilation

The file names in each response file are relative to the extracted root.
To use a cross compiler, compile the corresponding `.c` files once each,
keeping their relative paths and replacing the suffix with `.o`. For a
`.cpp.o` entry, remove just `.o` and compile with the target C++ compiler
using `-fno-exceptions -fno-rtti` and the chosen dialect. Supply
the target sysroot and the matching Lean include directory. Link each
response file separately against the target runtime, Lean libraries and
their dependencies. A host `lean` executable can generate all the C.
The target needs the corresponding compilers and compatible libraries.

Linux `stdbuf` also needs a [startup hook](stdbuf.md) next to the executable
in `lib/lutils-stdbuf.so`. Compile `native/stdbuf.cpp` and
`ir/Lutils/Stdbuf/Hook.c` with `-fPIC -O2 -ffunction-sections -fdata-sections`.
Link these two objects separately with the target C compiler using
`-shared -Wl,--gc-sections,-z,defs,-z,now,-z,relro` and
`-Wl,--version-script=commands/stdbuf.map`. The hook runs before the child
enters `main` and depends only on libc.

The [portability workflow](../.github/workflows/c-sources.yml) generates
C on x86-64 Linux. It uses the [compile and link checks](../tests/c_sources.sh)
to test several 64-bit targets.

| Target | What CI checks |
| --- | --- |
| Linux Arm64 | Cross-compile with GCC on x86-64, link on Arm64 and run smoke tests |
| FreeBSD 15 | Compile, link the port's static Lean libraries and run smoke tests |
| NetBSD 11 | Compile C objects in a NetBSD VM |
| Cygwin | Compile C objects with Cygwin GCC on Windows |

`//:sdk_headers` packages the host Lean headers separately for compiler
checks. The Linux Arm64 job compares the runtime header and allocator
configuration against its native SDK before linking. A successful object
build alone leaves ABI compatibility and runtime behavior unverified.
Commands using Linux-specific filesystems, ioctls or libraries still
depend on those services.
