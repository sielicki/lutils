# SPDX-License-Identifier: Apache-2.0
"""Bazel toolchain for Lean elaboration, object generation and linking."""

LEAN_TOOLCHAIN = Label("//bazel:lean_toolchain_type")

def _lean_toolchain(ctx):
    linker = ctx.files.linker
    if len(linker) > 1:
        fail("Expected at most one mold executable")
    return [platform_common.ToolchainInfo(
        mold = linker[0] if linker else None,
        headers = ctx.files.headers,
        lean = ctx.file.lean,
        leanc = ctx.file.leanc,
        sdk = ctx.file.sdk,
        backend = ctx.attr.backend,
    )]

lean_toolchain = rule(
    implementation = _lean_toolchain,
    attrs = {
        "linker": attr.label(default = "@lean_linker//:linker", cfg = "exec"),
        "headers": attr.label(mandatory = True),
        "lean": attr.label(allow_single_file = True, cfg = "exec", mandatory = True),
        "leanc": attr.label(allow_single_file = True, cfg = "exec", mandatory = True),
        "sdk": attr.label(allow_single_file = True, mandatory = True),
        "backend": attr.string(values = ["c", "llvm"], mandatory = True),
    },
)

def _selected_lean(ctx):
    # Preserve the original executable's real path so it can find its SDK.
    out = ctx.actions.declare_file(ctx.label.name)
    ctx.actions.symlink(
        output = out,
        target_file = ctx.toolchains[LEAN_TOOLCHAIN].lean,
        is_executable = True,
    )
    return [DefaultInfo(executable = out)]

selected_lean = rule(
    implementation = _selected_lean,
    executable = True,
    toolchains = [LEAN_TOOLCHAIN],
)
