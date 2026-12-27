# SPDX-License-Identifier: Apache-2.0
"""Fetch a native Linux SDK and index the Lean module graph in Starlark."""

load(":index.bzl", "write_index")

def _distribution(ctx):
    if ctx.os.name != "linux" or ctx.os.arch not in ("amd64", "x86_64", "aarch64", "arm64"):
        fail("lutils requires a Linux x86-64 or arm64 build host")
    version = ctx.attr.version
    platform = "linux_aarch64" if ctx.os.arch in ("aarch64", "arm64") else "linux"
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

def _local_index(ctx):
    sources = ctx.workspace_root.get_child("Lutils")
    ctx.watch_tree(sources)
    write_index(ctx, [sources], local = True)
    ctx.file("BUILD.bazel", "")

lean_index = repository_rule(implementation = _local_index)
