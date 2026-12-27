# SPDX-License-Identifier: Apache-2.0
"""Fetch a native Lean SDK and index the Lean module graph in Starlark."""

load(":index.bzl", "write_index")

def _darwin(ctx):
    return ctx.os.name.startswith("mac") or ctx.os.name == "darwin"

def _distribution(ctx):
    platform = "darwin" if _darwin(ctx) else ctx.os.name
    if ctx.os.arch in ("aarch64", "arm64"):
        platform += "_aarch64"
    if ctx.os.arch not in ("amd64", "x86_64", "aarch64", "arm64") or platform not in ctx.attr.sha256:
        fail("No pinned Lean SDK for {} {}".format(ctx.os.name, ctx.os.arch))
    version = ctx.attr.version
    prefix = "lean-{}-{}".format(version, platform)
    digest = ctx.attr.sha256[platform]
    ctx.download_and_extract(
        url = "https://github.com/leanprover/lean4/releases/download/v{}/{}.tar.zst".format(version, prefix),
        sha256 = digest,
        strip_prefix = prefix,
    )
    # Both tools locate the rest of their SDK relative to the real executable.
    # A change anywhere in the pinned archive invalidates all compiler actions.
    ctx.file("sdk.sha256", digest)
    _sdk_targets(ctx, "sdk.sha256")

def _sdk_targets(ctx, stamp):
    ctx.file("lean-version", ctx.attr.version + "\n")
    ctx.file("BUILD.bazel", """
exports_files(["bin/lean", "bin/leanc", "{}", "lean-version"])
exports_files(["bin/clang"])
filegroup(
    name = "static_libs",
    srcs = glob(["lib/*.a", "lib/lean/*.a"], allow_empty = True),
    visibility = ["//visibility:public"],
)
filegroup(
    name = "headers",
    srcs = glob(["include/lean/*.h"]),
    visibility = ["//visibility:public"],
)
""".format(stamp))

lean_distribution = repository_rule(
    implementation = _distribution,
    attrs = {
        "version": attr.string(mandatory = True),
        "sha256": attr.string_dict(mandatory = True),
    },
)

def _packages(ctx):
    for root, (repo, rev, digest) in ctx.attr.packages.items():
        ctx.download_and_extract(
            url = "https://codeload.github.com/{}/tar.gz/{}".format(repo, rev),
            type = "tar.gz",
            output = root,
            strip_prefix = repo.split("/")[-1] + "-" + rev,
            sha256 = digest,
        )
    # Duration needs only ParseIt's ASCII parser and input iterator. Its umbrella
    # imports also pull in Unicode tables and scalar arrays.
    write_index(ctx, [ctx.path(root).get_child(root) for root in ctx.attr.packages], omit = [
        "ParseIt",
        "ParseIt.Char",
        "ParseIt.Char.Unicode",
        "ParseIt.ScalarArray",
        "ParseIt.UTF",
    ])
    ctx.file("BUILD.bazel", 'exports_files(glob(["**/*.lean"]))\n')

lean_packages = repository_rule(
    implementation = _packages,
    attrs = {"packages": attr.string_list_dict(mandatory = True)},
)

def _host_cxx(ctx):
    # Probe once per toolchain configuration, independent of Lean source edits.
    # Pure Lean commands and source exports can be built without a host C++ driver.
    standard = None
    # Match rules_cc's local compiler selection.
    ctx.getenv("PATH")
    cc = ctx.getenv("CC") or ("clang" if _darwin(ctx) else "gcc")
    driver = ctx.path(cc) if cc.startswith("/") else ctx.which(cc)
    if driver and driver.exists:
        ctx.watch(driver)
        for dialect in ["c++26", "c++2c", "c++23", "c++2b"]:
            flag = "-std=" + dialect
            if ctx.execute([driver, flag, "-x", "c++", "-E", "/dev/null"]).return_code == 0:
                standard = flag
                break
    ctx.file("platform.bzl", "CXX_STANDARD = {}\n".format(repr(standard)))
    ctx.file("BUILD.bazel", "")

host_cxx = repository_rule(implementation = _host_cxx, configure = True)

def _local_index(ctx):
    sources = ctx.workspace_root.get_child("Lutils")
    ctx.watch_tree(sources)
    write_index(ctx, [sources], local = True)
    ctx.file("platform.bzl", "DARWIN = {}\n".format(_darwin(ctx)))
    ctx.file("BUILD.bazel", "")

lean_index = repository_rule(implementation = _local_index)

def _llvm_sdk(ctx):
    # Nix store paths identify the entire immutable compiler and its dependencies.
    # Avoid hashing or staging gigabytes of oleans for each Lean action.
    if ctx.os.name != "linux":
        fail("The optional LLVM SDK currently supports Linux only")
    path = ctx.getenv("LEAN_LLVM_SDK")
    if not path:
        fail('Set LEAN_LLVM_SDK="$(nix build --no-link --print-out-paths .#lean-llvm)" for --config=llvm')
    root = ctx.path(path).realpath
    if str(root.dirname) != "/nix/store":
        fail("Expected an immutable Lean SDK under /nix/store, got " + str(root))
    lean = root.get_child("bin", "lean")
    if not lean.exists or not root.get_child("bin", "leanc").exists:
        fail("Missing lean or leanc in " + str(root))
    version = ctx.execute([lean, "--version"])
    features = ctx.execute([lean, "--features"])
    if version.return_code or ("version " + ctx.attr.version + ",") not in version.stdout:
        fail("Expected Lean {} in {}, got {}".format(ctx.attr.version, root, version.stdout + version.stderr))
    if features.return_code or "[LLVM]" not in features.stdout or not root.get_child("lib", "lean", "lean.h.bc").exists:
        fail("Lean SDK must support LLVM and include lib/lean/lean.h.bc")
    ctx.symlink(root.get_child("bin"), "bin")
    ctx.file("sdk.id", str(root) + "\n")
    ctx.symlink(root.get_child("include"), "include")
    _sdk_targets(ctx, "sdk.id")

lean_llvm = repository_rule(
    implementation = _llvm_sdk,
    configure = True,
    attrs = {"version": attr.string(mandatory = True)},
)

def _linker(ctx):
    mode = ctx.getenv("LUTILS_LINKER", "auto")
    if mode not in ["auto", "sdk", "mold"]:
        fail("LUTILS_LINKER must be auto, sdk or mold")
    linker = None
    if mode != "sdk" and ctx.os.name == "linux":
        # Track PATH and the executable separately. An upgrade in place must
        # invalidate links even if the compiler and linker flags stay the same.
        ctx.getenv("PATH")
        linker = ctx.which("ld.mold") or ctx.which("mold")
    if mode == "mold" and not linker:
        fail("LUTILS_LINKER=mold requires mold on PATH on Linux")
    if linker:
        ctx.watch(linker)
        ctx.symlink(linker, "ld.mold")
    ctx.file("BUILD.bazel", """
filegroup(
    name = "linker",
    srcs = {},
    visibility = ["//visibility:public"],
)
""".format(repr(["ld.mold"] if linker else [])))

lean_linker = repository_rule(implementation = _linker, configure = True)
