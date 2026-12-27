# SPDX-License-Identifier: Apache-2.0
"""One elaboration and object compilation per module, one link per executable."""

load("@host_cxx//:platform.bzl", "CXX_STANDARD")
load("@lean_index//:platform.bzl", "DARWIN")
load(":native.bzl", "native_bindings")
load(":static.bzl", "link_static")
load(":toolchain.bzl", "LEAN_TOOLCHAIN")

LeanInfo = provider(
    doc = "Artifacts shared by all consumers of a Lean module.",
    fields = {
        "imports": "Transitive olean and split-module artifacts required by the compiler.",
        "ide": "Transitive ilean indexes for editor tooling, never compiler inputs.",
        "objects": "Transitive Lean and native objects for standalone links.",
        "sources": "Transitive portable sources and their project headers.",
    },
)

def _run(ctx, tool, mnemonic, args, inputs, outputs, env = {}):
    ctx.actions.run(
        executable = tool,
        arguments = args,
        inputs = depset([ctx.toolchains[LEAN_TOOLCHAIN].sdk], transitive = [inputs]),
        toolchain = LEAN_TOOLCHAIN,
        outputs = outputs,
        mnemonic = mnemonic,
        progress_message = mnemonic + " %{label}",
        env = env,
        # The SDK is installed in the local external repository. Cache results,
        # but do not send just the two driver files to a remote executor.
        execution_requirements = {"no-remote-exec": "1"},
    )

def _object(ctx, src, stem, headers = []):
    obj = ctx.actions.declare_file("obj/" + stem + ".o")
    args = ["-c", src.path, "-o", obj.path, "-O2", "-DNDEBUG", "-fPIC",
            "-ffunction-sections", "-fdata-sections"]
    env = {}
    if src.extension == "cpp":
        args.extend([CXX_STANDARD or "-std=c++23", "-fno-exceptions", "-fno-rtti"])
        env = {"LEAN_CC": "/usr/bin/c++", "PATH": "/usr/bin:/bin"}
    _run(ctx, ctx.toolchains[LEAN_TOOLCHAIN].leanc, "LeanObject", args, depset([src] + headers), [obj], env)
    return obj

def _native(ctx):
    src = ctx.file.src
    obj = _object(ctx, src, src.short_path, ctx.files.headers)
    return [
        DefaultInfo(files = depset([obj])),
        OutputGroupInfo(c_sources = depset([src] + ctx.files.headers)),
    ]

_native_object = rule(
    implementation = _native,
    toolchains = [LEAN_TOOLCHAIN],
    attrs = {
        "src": attr.label(allow_single_file = [".cpp"], mandatory = True),
        "headers": attr.label_list(allow_files = [".hpp"]),
    },
)

def _compile(ctx, src, stem, imports, split = False, entry = False):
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
    tools = ctx.toolchains[LEAN_TOOLCHAIN]
    args = ["-j1", "--setup=" + setup.path, "-o", outputs[0].path, "-c", c.path]
    # Lean supports both outputs in one frontend pass. Keep the C export
    # available to cross-compilers even when leanc consumes LLVM bitcode.
    code = c
    generated = [c]
    if tools.backend == "llvm":
        code = ctx.actions.declare_file("ir/" + stem + ".bc")
        args.extend(["-b", code.path])
        generated.append(code)
    ide = []
    if not entry:
        index = ctx.actions.declare_file("lib/" + stem + ".ilean")
        args.extend(["-i", index.path])
        ide.append(index)
    _run(ctx, tools.lean, "LeanCompile", args + [src.path],
         depset([src, setup], transitive = imports), outputs + ide + generated,
         {"LEAN_PATH": ctx.bin_dir.path + "/lib"})
    return struct(imports = outputs, ide = ide, c = c, code = code)

def _module(ctx):
    stem = ctx.label.name.replace(".", "/")
    src = ctx.file.src
    deps = [dep[LeanInfo] for dep in ctx.attr.deps]
    imports = [dep.imports for dep in deps]
    module = _compile(ctx, src, stem, imports, ctx.attr.split)
    obj = _object(ctx, module.code, stem)
    info = LeanInfo(
        imports = depset(module.imports, transitive = imports),
        ide = depset(module.ide, transitive = [dep.ide for dep in deps]),
        objects = depset([obj] + ctx.files.native_objects, transitive = [dep.objects for dep in deps]),
        sources = depset([module.c], transitive = [dep.sources for dep in deps] + [
            target[OutputGroupInfo].c_sources
            for target in ctx.attr.native_objects
        ]),
    )
    return [
        DefaultInfo(files = depset(module.imports + [obj])),
        OutputGroupInfo(c_sources = info.sources, lean_imports = info.imports, lean_ide = info.ide),
        info,
    ]

_lean_module = rule(
    implementation = _module,
    toolchains = [LEAN_TOOLCHAIN],
    attrs = {
        "src": attr.label(allow_single_file = [".lean"], mandatory = True),
        "deps": attr.label_list(providers = [LeanInfo]),
        "native_objects": attr.label_list(),
        "split": attr.bool(),
    },
)

def _stdio(ctx):
    # Run before the child's main, without initializing Lean in the child.
    # Only the scalar exports referenced by the stdio adapter may survive.
    # Undefined runtime references are a link error.
    policy = ctx.attr.policy[LeanInfo]
    adapter = _object(ctx, ctx.file.src, "native/stdbuf.cpp")
    exports = ctx.actions.declare_file("commands/stdbuf.map")
    ctx.actions.write(exports, "{ local: *; };\n")
    out = ctx.actions.declare_file("bin/lib/lutils-stdbuf.so")
    objects = depset([adapter], transitive = [policy.objects])
    ctx.actions.run(
        executable = "/usr/bin/cc",
        toolchain = None,
        arguments = [
            "-shared", "-Wl,--gc-sections,-z,defs,-z,now,-z,relro",
            "-Wl,--version-script=" + exports.path, "-o", out.path,
            ctx.actions.args().add_all(objects),
        ],
        inputs = depset([exports], transitive = [objects]),
        outputs = [out],
        mnemonic = "StdbufLink",
        env = {"PATH": "/usr/bin:/bin"},
        execution_requirements = {"no-remote-exec": "1"},
    )
    return [
        DefaultInfo(files = depset([out])),
        OutputGroupInfo(
            lean_imports = policy.imports,
            lean_ide = policy.ide,
            c_sources = depset([ctx.file.src, exports], transitive = [policy.sources]),
        ),
    ]

_stdbuf_hook = rule(
    implementation = _stdio,
    toolchains = [LEAN_TOOLCHAIN],
    attrs = {
        "policy": attr.label(providers = [LeanInfo], mandatory = True),
        "src": attr.label(allow_single_file = [".cpp"]),
    },
)

def _manifest_item(src):
    # Match pkg_files' repository-relative paths. Preserve .cpp for the
    # target compiler selection in tests/c_sources.sh.
    if src.extension not in ("c", "cpp"):
        return None
    path = src.short_path
    if path.startswith("../"):
        path = path.split("/", 2)[2]
    return path.removesuffix(".c") + ".o"

def _command_outputs(ctx, entry, dep):
    sources = depset([entry], transitive = [dep.sources])
    manifest = ctx.actions.declare_file("commands/" + ctx.attr.command + ".rsp")
    items = ctx.actions.args().set_param_file_format("multiline")
    items.add_all(sources, map_each = _manifest_item)
    ctx.actions.write(manifest, items)
    return OutputGroupInfo(
        c_sources = depset([manifest], transitive = [sources]),
        lean_imports = dep.imports,
        lean_ide = dep.ide,
    )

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
    entry = _compile(ctx, src, stem, [dep.imports], entry = True)
    main = _object(ctx, entry.code, stem)
    directory = "mutants/" + ctx.attr.variant if ctx.attr.variant else "bin"
    exe = ctx.actions.declare_file(directory + "/" + ctx.attr.command)
    objects = depset([main], transitive = [dep.objects])
    if "lutils_static" in ctx.features:
        if DARWIN:
            fail("--config=static requires a Linux host")
        link_static(ctx, objects, exe)
    else:
        flags = ["-Wl,-dead_strip"] if DARWIN else ["-Wl,--gc-sections", "-Wl,-s"]
        args = ctx.actions.args()
        args.add("-o", exe).add_all(flags)
        tools = ctx.toolchains[LEAN_TOOLCHAIN]
        inputs = objects
        if tools.mold:
            # --ld-path takes precedence over the bundled Clang's -fuse-ld.
            # Let Bazel parallelize independent links across CPUs.
            args.add(tools.mold, format = "--ld-path=%s")
            args.add("-Wl,--thread-count=1")
            inputs = depset([tools.mold], transitive = [objects])
        args.add_all(objects)
        _run(ctx, tools.leanc, "LeanLink", [args], inputs, [exe])
    result = [DefaultInfo(executable = exe, runfiles = ctx.runfiles(files = ctx.files.runtime))]
    if not ctx.attr.variant:
        result.append(_command_outputs(ctx, entry.c, dep))
    return result

_lean_binary = rule(
    implementation = _binary,
    executable = True,
    toolchains = [LEAN_TOOLCHAIN],
    attrs = {
        "_archives": attr.label(default = "@lean//:static_libs"),
        "_clang": attr.label(default = "@lean//:bin/clang", allow_single_file = True, cfg = "exec"),
        "_sdk_stamp": attr.label(default = "@lean//:sdk.sha256", allow_single_file = True),
        "module": attr.label(providers = [LeanInfo], mandatory = True),
        "tag": attr.string(),
        "command": attr.string(),
        "variant": attr.string(),
        "runtime": attr.label_list(allow_files = True),
    },
)

def applet_stem(command):
    """Return the file stem for tests and generated target names."""
    return {"[": "bracket", "[[": "double_bracket"}.get(command, command)

def applet_target(command):
    """Keep the existing //:rpm package target distinct from bin/rpm."""
    return "rpm_cli" if command == "rpm" else applet_stem(command)

def lutils_binaries(modules, libraries, applets):
    """Generate public command targets and private, shared module targets."""
    bindings = native_bindings(modules, _native_object)
    for name, (imports, split, _) in (modules | libraries).items():
        prefix = "" if name in modules else "@lean_packages//:" + name.split(".")[0] + "/"
        _lean_module(
            name = name,
            src = prefix + name.replace(".", "/") + ".lean",
            deps = [":" + dep for dep in imports],
            native_objects = bindings.get(name, []),
            split = split,
        )

    _stdbuf_hook(
        name = "stdbuf_hook",
        policy = ":Lutils.Stdbuf.Hook",
        src = "native/stdbuf.cpp",
        tags = ["manual"],
    )
    commands = []
    for command, (module, tag) in applets.items():
        target = applet_target(command)
        _lean_binary(
            name = target,
            module = ":" + module,
            tag = tag,
            command = command,
            runtime = [":stdbuf_hook"] if command == "stdbuf" and not DARWIN else [],
            visibility = ["//visibility:public"],
        )
        commands.append(":" + target)
    # A cached link can leave intermediate inputs in the disk cache. The
    # installed stdbuf looks for its helper beside the binaries, so include
    # it in the requested outputs even when no linker action runs.
    native.filegroup(name = "applet_executables", srcs = commands)
    native.filegroup(
        name = "applets",
        srcs = [":applet_executables"] + ([] if DARWIN else [":stdbuf_hook"]),
        visibility = ["//visibility:public"],
    )
    native.filegroup(name = "lean_imports", srcs = commands + [":stdbuf_hook"], output_group = "lean_imports")
    native.filegroup(name = "lean_indexes", srcs = commands + [":stdbuf_hook"], output_group = "lean_ide")
    native.filegroup(name = "lean_ide", srcs = [":lean_imports", ":lean_indexes"])
    native.filegroup(name = "command_sources", srcs = commands + [":stdbuf_hook"], output_group = "c_sources")
    return bindings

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

def lean_mutant(name, modules, applets, bindings, command, module, before, after):
    """Recompile an applet and one direct import under unique test-only module names."""
    root, tag = applets[command]
    if module not in modules[root][0] or not before or before == after:
        fail("Expected one edit in a direct dependency of " + root)
    prefix = "Mutants." + name + "."
    for original in [module, root]:
        imports, split, _ = modules[original]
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
            native_objects = bindings.get(original, []),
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
