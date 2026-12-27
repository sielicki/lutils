# SPDX-License-Identifier: Apache-2.0
"""One elaboration and C compilation per module, one link per executable."""

load("@host_cxx//:platform.bzl", "CXX_STANDARD")
load("@lean_index//:platform.bzl", "DARWIN")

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
    if src.extension == "cpp":
        args.extend([CXX_STANDARD or "-std=c++23", "-fno-exceptions", "-fno-rtti"])
        env = {"LEAN_CC": "/usr/bin/c++", "PATH": "/usr/bin:/bin"}
    elif system:
        # These sources need the host's system headers.
        env = {"LEAN_CC": "/usr/bin/cc", "PATH": "/usr/bin:/bin"}
    _run(ctx, ctx.file._leanc, "LeanObject", args, depset([src] + headers), [obj], env)
    return obj

def _native(ctx):
    objects = [_object(ctx, src, "native/" + src.basename, ctx.files.headers, ctx.attr.system)
               for src in ctx.files.srcs]
    return [
        DefaultInfo(files = depset(objects)),
        OutputGroupInfo(c_sources = depset(ctx.files.srcs + ctx.files.headers)),
    ]

_native_objects = rule(
    implementation = _native,
    attrs = dict(_TOOLS, **{
        "srcs": attr.label_list(allow_files = [".c", ".cpp"]),
        "headers": attr.label_list(allow_files = [".h", ".hpp"]),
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
    return outputs, c

def _module(ctx):
    stem = ctx.label.name.replace(".", "/")
    src = ctx.file.src
    deps = [dep[LeanInfo] for dep in ctx.attr.deps]
    imports = [dep.imports for dep in deps]
    outputs, c = _compile(ctx, src, stem, imports, ctx.attr.split, ctx.files.data)
    obj = _object(ctx, c, stem)
    sources = [t[OutputGroupInfo].c_sources for t in ctx.attr.deps + ctx.attr.native_objects]
    return [
        DefaultInfo(files = depset(outputs + [obj])),
        OutputGroupInfo(c_sources = depset([c], transitive = sources)),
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

def _c_sources(ctx, entry, modules, imports):
    # Mirror pkg_files' repository-relative paths. The response file lists
    # only this entry point and its transitive objects, one per line.
    sources = depset([entry], transitive = [modules])
    objects = []
    for src in sources.to_list():
        if src.extension not in ("c", "cpp"):
            continue
        path = src.short_path
        if path.startswith("../"):
            path = path.split("/", 2)[2]
        # Preserve .cpp in the object name for target compiler selection.
        objects.append(path.removesuffix(".c") + ".o")
    manifest = ctx.actions.declare_file("commands/" + ctx.attr.command + ".rsp")
    ctx.actions.write(manifest, "\n".join(objects) + "\n")
    return OutputGroupInfo(c_sources = depset([manifest], transitive = [sources]), lean_imports = imports)

def _binary(ctx):
    dep = ctx.attr.module[LeanInfo]
    stem = "Entry" + ctx.attr.tag + ctx.attr.variant
    src = ctx.actions.declare_file("entry/" + stem + ".lean")
    ctx.actions.write(src, """-- SPDX-License-Identifier: Apache-2.0
import {module}
open Lutils
def main (args : List String) : IO UInt32 :=
  AppletSpec.run (α := {tag}) (AppletSpec.name (α := {tag})) args
""".format(module = ctx.attr.module.label.name, tag = ctx.attr.tag))
    _, c = _compile(ctx, src, stem, [dep.imports])
    main = _object(ctx, c, stem)
    directory = "mutants/" + ctx.attr.variant if ctx.attr.variant else "bin"
    exe = ctx.actions.declare_file(directory + "/" + ctx.attr.command)
    objects = depset([main], transitive = [dep.objects])
    flags = ["-Wl,-dead_strip"] if DARWIN else ["-Wl,--gc-sections", "-Wl,-s"]
    _run(ctx, ctx.file._leanc, "LeanLink", ["-o", exe.path] + flags +
         [obj.path for obj in objects.to_list()], objects, [exe])
    result = [DefaultInfo(executable = exe)]
    if not ctx.attr.variant:
        result.append(_c_sources(ctx, c, ctx.attr.module[OutputGroupInfo].c_sources, dep.imports))
    return result

_lean_binary = rule(
    implementation = _binary,
    executable = True,
    attrs = dict(_TOOLS, **{
        "module": attr.label(providers = [LeanInfo]),
        "tag": attr.string(),
        "command": attr.string(),
        "variant": attr.string(),
    }),
)

def applet_stem(command):
    """Return the file stem for tests and generated target names."""
    return {"[": "bracket", "[[": "double_bracket"}.get(command, command)

def applet_target(command):
    """Keep the existing //:rpm package target distinct from bin/rpm."""
    return "rpm_cli" if command == "rpm" else applet_stem(command)

def lutils_binaries(modules, libraries, applets):
    """Generate public command targets and private, shared module targets."""
    bindings = {}
    for src in native.glob(["native/commands/*.cpp"]):
        stem = src.removeprefix("native/commands/").removesuffix(".cpp")
        module = "Lutils." + stem + ".Main"
        if module not in modules:
            fail("No matching Lean module for " + src)
        target = "native_" + stem
        _native_objects(
            name = target,
            srcs = [src],
            headers = ["native/fd.hpp", "native/ffi.hpp"],
            system = True,
        )
        bindings[module] = ":" + target

    _native_objects(
        name = "pipe_objects",
        srcs = ["native/pipe_reader.cpp"],
        headers = ["native/fd.hpp", "native/ffi.hpp"],
        system = True,
    )
    _native_objects(name = "filter_objects", srcs = ["native/tar_filter.cpp"], system = True)
    _native_objects(
        name = "tar_objects",
        srcs = ["native/tar_attributes.cpp", "native/tar_extract.cpp"],
        headers = ["native/fd.hpp", "native/tar_extract.hpp"],
        system = True,
    )
    _native_objects(
        name = "posix_objects",
        srcs = [
            "native/accounts.c",
            "native/acl.c",
            "native/copy.c",
            "native/devices.c",
            "native/filesystem.c",
            "native/find.c",
            "native/process.c",
            "native/regex.c",
            "native/shred.c",
            "native/timestamps.c",
        ],
        headers = ["native/posix.h"],
        system = True,
    )
    _native_objects(
        name = "unicode_objects",
        srcs = ["@lean_packages//:unicode_c"],
        headers = ["@lean_packages//:UnicodeBasic/UnicodeCLib/basic.h"],
    )
    for name, (imports, split, posix) in (modules | libraries).items():
        prefix = "" if name in modules else "@lean_packages//:" + name.split(".")[0] + "/"
        objects = [":posix_objects"] if posix else []
        if name in bindings:
            objects.append(bindings[name])
        if name == "Lutils.Shared.PipeReader":
            objects.append(":pipe_objects")
        if name == "Lutils.Shared.Compression":
            objects.append(":filter_objects")
        if name == "Lutils.Tar.Main":
            objects.append(":tar_objects")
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
        target = applet_target(command)
        _lean_binary(
            name = target,
            module = ":" + module,
            tag = tag,
            command = command,
            visibility = ["//visibility:public"],
        )
        commands.append(":" + target)
    native.filegroup(name = "applets", srcs = commands, visibility = ["//visibility:public"])
    native.filegroup(name = "lean_imports", srcs = commands, output_group = "lean_imports")
    native.filegroup(name = "command_sources", srcs = commands, output_group = "c_sources")

def _mutant_src_impl(ctx):
    out = ctx.actions.declare_file("mutants/" + ctx.label.name + ".lean")
    ctx.actions.expand_template(
        template = ctx.file.src,
        output = out,
        substitutions = ctx.attr.changes,
    )
    return [DefaultInfo(files = depset([out]))]

_mutant_src = rule(
    implementation = _mutant_src_impl,
    attrs = {
        "src": attr.label(allow_single_file = [".lean"]),
        "changes": attr.string_dict(),
    },
)

def lean_mutant(name, modules, applets, command, module, before, after):
    """Recompile an applet and one direct import under unique test-only module names."""
    root, tag = applets[command]
    if module not in modules[root][0] or not before or before == after:
        fail("Expected one edit in a direct dependency of " + root)
    prefix = "Mutants." + name + "."
    for original in [module, root]:
        imports, split, posix = modules[original]
        target = prefix + original
        changes = {before: after} if original == module else {
            "import " + module: "import " + prefix + module,
        }
        _mutant_src(
            name = target + "_source",
            src = original.replace(".", "/") + ".lean",
            changes = changes,
            testonly = True,
        )
        _lean_module(
            name = target,
            src = ":" + target + "_source",
            deps = [":" + (prefix + dep if dep == module else dep) for dep in imports],
            native_objects = [":posix_objects"] if posix else [],
            split = split,
            testonly = True,
        )
    _lean_binary(
        name = name,
        module = ":" + prefix + root,
        tag = tag,
        command = command,
        variant = name,
        testonly = True,
    )
