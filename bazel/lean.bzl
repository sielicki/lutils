"""One elaboration and C compilation per module, one link per executable."""

LeanInfo = provider(fields = ["imports", "objects"])

_TOOLS = {
    "_lean": attr.label(default = "@lean//:bin/lean", allow_single_file = True, cfg = "exec"),
    "_leanc": attr.label(default = "@lean//:bin/leanc", allow_single_file = True, cfg = "exec"),
    "_sdk": attr.label(default = "@lean//:sdk.sha256", allow_single_file = True),
}

def _run(ctx, tool, mnemonic, args, inputs, outputs, env = {}):
    ctx.actions.run(
        executable = tool,
        arguments = args,
        inputs = depset([ctx.file._sdk], transitive = [inputs]),
        outputs = outputs,
        mnemonic = mnemonic,
        progress_message = mnemonic + " %{label}",
        env = env,
        # The SDK is installed in the local external repository. Cache results,
        # but do not send just the two driver files to a remote executor.
        execution_requirements = {"no-remote-exec": "1"},
    )

def _object(ctx, src, stem, headers = [], system = False):
    obj = ctx.actions.declare_file("obj/" + stem + ".o")
    args = ["-c", src.path, "-o", obj.path, "-O2", "-DNDEBUG", "-fPIC",
            "-ffunction-sections", "-fdata-sections"]
    if stem.startswith("ScalarArray"):
        args.append("-falign-loops=64")
    env = {}
    if system:
        # The release sysroot does not include the Linux kernel headers.
        env = {"LEAN_CC": "/usr/bin/cc", "PATH": "/usr/bin:/bin"}
    _run(ctx, ctx.file._leanc, "LeanObject", args, depset([src] + headers), [obj], env)
    return obj

def _native(ctx):
    objects = [_object(ctx, src, "native/" + src.basename, ctx.files.headers, ctx.attr.system)
               for src in ctx.files.srcs]
    return [DefaultInfo(files = depset(objects))]

_native_objects = rule(
    implementation = _native,
    attrs = dict(_TOOLS, **{
        "srcs": attr.label_list(allow_files = [".c"]),
        "headers": attr.label_list(allow_files = [".h"]),
        "system": attr.bool(),
    }),
)

def _compile(ctx, src, stem, imports, split = False, data = []):
    # Sandbox sources are symlinks outside the execroot. Assign the module
    # name explicitly so Lean never has to infer it from a resolved path.
    setup = ctx.actions.declare_file("ir/" + stem + ".setup.json")
    ctx.actions.write(setup, json.encode({
        "name": stem.replace("/", "."),
        "isModule": split,
        "importArts": {},
        "dynlibs": [],
        "plugins": [],
        "options": {},
    }))
    c = ctx.actions.declare_file("ir/" + stem + ".c")
    outputs = [ctx.actions.declare_file("lib/" + stem + ".olean")]
    if split:
        # The Lean module system keeps private declarations and IR separately.
        for suffix in [".olean.private", ".olean.server", ".ir", ".ir.sig"]:
            outputs.append(ctx.actions.declare_file("lib/" + stem + suffix))
    _run(ctx, ctx.file._lean, "LeanCompile", [
        "-j1", "--setup=" + setup.path, "-o", outputs[0].path, "-c", c.path, src.path,
    ], depset([src, setup] + data, transitive = imports), outputs + [c], {"LEAN_PATH": ctx.bin_dir.path + "/lib"})
    return outputs, _object(ctx, c, stem)

def _module(ctx):
    stem = ctx.label.name.replace(".", "/")
    src = ctx.file.src
    deps = [dep[LeanInfo] for dep in ctx.attr.deps]
    imports = [dep.imports for dep in deps]
    outputs, obj = _compile(ctx, src, stem, imports, ctx.attr.split, ctx.files.data)
    return [
        DefaultInfo(files = depset(outputs + [obj])),
        LeanInfo(
            imports = depset(outputs, transitive = imports),
            objects = depset([obj] + ctx.files.native_objects, transitive = [dep.objects for dep in deps]),
        ),
    ]

_lean_module = rule(
    implementation = _module,
    attrs = dict(_TOOLS, **{
        "src": attr.label(allow_single_file = [".lean"]),
        "deps": attr.label_list(providers = [LeanInfo]),
        "native_objects": attr.label_list(),
        "data": attr.label_list(allow_files = True),
        "split": attr.bool(),
    }),
)

def _binary(ctx):
    dep = ctx.attr.module[LeanInfo]
    stem = "Entry" + ctx.attr.tag
    src = ctx.actions.declare_file("entry/" + stem + ".lean")
    ctx.actions.write(src, """import {module}
open Lutils
def main (args : List String) : IO UInt32 :=
  AppletSpec.run (α := {tag}) (AppletSpec.name (α := {tag})) args
""".format(module = ctx.attr.module.label.name, tag = ctx.attr.tag))
    _, main = _compile(ctx, src, stem, [dep.imports])
    exe = ctx.actions.declare_file("bin/" + ctx.attr.command)
    objects = depset([main], transitive = [dep.objects])
    _run(ctx, ctx.file._leanc, "LeanLink", [
        "-o", exe.path, "-Wl,--gc-sections", "-Wl,-s",
    ] + [obj.path for obj in objects.to_list()], objects, [exe])
    return [DefaultInfo(executable = exe)]

_lean_binary = rule(
    implementation = _binary,
    executable = True,
    attrs = dict(_TOOLS, **{
        "module": attr.label(providers = [LeanInfo]),
        "tag": attr.string(),
        "command": attr.string(),
    }),
)

def lutils_binaries(modules, libraries, applets):
    """Generate public command targets and private, shared module targets."""
    _native_objects(name = "posix_objects", srcs = ["native/posix.c"], system = True)
    _native_objects(
        name = "unicode_objects",
        srcs = ["@lean_packages//:unicode_c"],
        headers = ["@lean_packages//:UnicodeBasic/UnicodeCLib/basic.h"],
    )
    for name, (imports, split, posix) in (modules | libraries).items():
        prefix = "" if name in modules else "@lean_packages//:" + name.split(".")[0] + "/"
        objects = [":posix_objects"] if posix else []
        if name == "UnicodeBasic":
            objects.append(":unicode_objects")
        _lean_module(
            name = name,
            src = prefix + name.replace(".", "/") + ".lean",
            deps = [":" + dep for dep in imports],
            native_objects = objects,
            data = ["@lean_packages//:unicode_data"] if name == "UnicodeBasic.TableLookup" else [],
            split = split,
        )

    commands = []
    for command, (module, tag) in applets.items():
        target = "bracket" if command == "[" else command
        _lean_binary(
            name = target,
            module = ":" + module,
            tag = tag,
            command = command,
            visibility = ["//visibility:public"],
        )
        commands.append(":" + target)
    native.filegroup(name = "applets", srcs = commands, visibility = ["//visibility:public"])
