# SPDX-License-Identifier: Apache-2.0
"""Compile native adapters as PIC objects using Bazel's target C++ toolchain."""

load("@host_cxx//:platform.bzl", "CXX_STANDARD")
load("@lean_index//:platform.bzl", "DARWIN")
load("@rules_cc//cc:action_names.bzl", "ACTION_NAMES")
load("@rules_cc//cc:find_cc_toolchain.bzl", "CC_TOOLCHAIN_TYPE", "find_cc_toolchain", "use_cc_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load(":toolchain.bzl", "LEAN_TOOLCHAIN")

def _compiler(ctx):
    cc = find_cc_toolchain(ctx)
    features = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc,
        requested_features = ctx.features,
        unsupported_features = ctx.disabled_features,
    )
    return cc, features

def _compile(ctx, cc, features, headers, sdk_headers):
    includes = []
    if sdk_headers:
        includes.append(sdk_headers[0].dirname.removesuffix("/lean"))
    _, outputs = cc_common.compile(
        actions = ctx.actions,
        cc_toolchain = cc,
        feature_configuration = features,
        name = ctx.label.name,
        srcs = [ctx.file.src],
        private_hdrs = headers + sdk_headers,
        system_includes = includes,
        user_compile_flags = [
            CXX_STANDARD or "-std=c++23",
            "-O2",
            "-DNDEBUG",
            "-fno-exceptions",
            "-fno-rtti",
            "-ffunction-sections",
            "-fdata-sections",
        ],
        # Apple Clang emits position-independent code by default and does
        # not advertise a separate PIC action. Select just one variant.
        disallow_pic_outputs = DARWIN,
        disallow_nopic_outputs = not DARWIN,
    )
    return outputs.objects if DARWIN else outputs.pic_objects

def _native(ctx):
    cc, features = _compiler(ctx)
    objects = _compile(ctx, cc, features, ctx.files.headers, ctx.toolchains[LEAN_TOOLCHAIN].headers)
    return [
        DefaultInfo(files = depset(objects)),
        OutputGroupInfo(c_sources = depset([ctx.file.src] + ctx.files.headers)),
    ]

native_object = rule(
    implementation = _native,
    toolchains = [LEAN_TOOLCHAIN] + use_cc_toolchain(),
    fragments = ["cpp"],
    attrs = {
        "src": attr.label(allow_single_file = [".cpp"], mandatory = True),
        "headers": attr.label_list(allow_files = [".hpp"]),
    },
)

def link_stdio_hook(ctx, policy_objects, exports, out):
    """Keep the Linux loader hook free of Lean and C++ runtime dependencies."""
    cc, features = _compiler(ctx)
    adapter = _compile(ctx, cc, features, [], [])
    objects = depset(adapter, transitive = [policy_objects])
    driver = cc_common.get_tool_for_action(
        feature_configuration = features,
        action_name = ACTION_NAMES.cpp_link_dynamic_library,
    )
    ctx.actions.run(
        executable = driver,
        tools = cc.all_files,
        toolchain = CC_TOOLCHAIN_TYPE,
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
