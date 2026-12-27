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
    ctx.file("lean-version", version + "\n")
    ctx.file("BUILD.bazel", """
exports_files(["bin/lean", "bin/leanc", "sdk.sha256", "lean-version"])
filegroup(
    name = "headers",
    srcs = glob(["include/lean/*.h"]),
    visibility = ["//visibility:public"],
)
""")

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
    write_index(ctx, [ctx.path(root).get_child(root) for root in ctx.attr.packages])
    ctx.file("BUILD.bazel", """
exports_files(glob(["**/*.lean", "UnicodeBasic/UnicodeCLib/*"]))
filegroup(
    name = "unicode_data",
    srcs = glob(["UnicodeBasic/data/*.txt"]),
    visibility = ["//visibility:public"],
)
filegroup(
    name = "unicode_c",
    srcs = glob(["UnicodeBasic/UnicodeCLib/*.c"]),
    visibility = ["//visibility:public"],
)
""")

lean_packages = repository_rule(
    implementation = _packages,
    attrs = {"packages": attr.string_list_dict(mandatory = True)},
)

def _host_cxx(ctx):
    # Probe once per toolchain configuration, independent of Lean source edits.
    # C-only commands and source exports can be built without a host C++ driver.
    standard = None
    driver = ctx.path("/usr/bin/c++")
    if driver.exists:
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
