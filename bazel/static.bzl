# SPDX-License-Identifier: Apache-2.0
"""Link the applet object closure with the static Linux runtime and system libc."""

def link_static(ctx, objects, exe):
    """Link only. Ordinary and static targets share the very same object actions."""
    archives = ctx.attr._archives[DefaultInfo].files
    sdk = ctx.file._clang.dirname.removesuffix("/bin")
    args = ctx.actions.args()
    args.add_all(["-static", "-fuse-ld=lld", "-Wl,--gc-sections,--icf=safe,-s"])
    args.add("-o", exe).add_all(objects)
    args.add("-L" + sdk + "/lib/lean").add("-L" + sdk + "/lib")
    args.add_all([
        "-Wl,--start-group",
        "-lleancpp", "-lLean", "-lStd", "-lInit", "-lleanrt", "-lcadical",
        "-lc++", "-lc++abi", "-lunwind", "-lgmp", "-luv", "-lssl", "-lcrypto",
        "-lm", "-lpthread", "-ldl", "-Wl,--end-group",
    ])
    ctx.actions.run(
        executable = ctx.file._clang,
        arguments = [args],
        inputs = depset([ctx.file._sdk_stamp], transitive = [objects, archives]),
        outputs = [exe],
        mnemonic = "LeanStaticLink",
        progress_message = "Linking static %{label}",
        env = {"PATH": "/usr/bin:/bin"},
        execution_requirements = {"no-remote-exec": "1"},
        toolchain = None,
    )
