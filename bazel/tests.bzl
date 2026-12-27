# SPDX-License-Identifier: Apache-2.0
"""Run the reference corpus one executable at a time in the pinned Nix shell."""

load(":lean.bzl", "applet_stem", "applet_target")

# Only reuse results for commands whose cases depend on fixed inputs.
_CACHEABLE = (
    "base32 base64 basename basenc cat comm cut dirname echo expand expr factor " +
    "fmt fold head join nl numfmt od paste printf rev seq sort tac tail tr " +
    "tsort unexpand uniq wc"
).split(" ")

# Nix store paths identify the same immutable fixtures and reference tools
# used by the unfiltered CI run. Keep the rest of the client environment out.
_NIX_ENV = [
    "PATH",
    "LOCALE_ARCHIVE",
    "LUTILS_TEST_SOURCES",
] + ["LUTILS_" + name + "_BIN" for name in [
    "BUSYBOX", "GNU", "UUTILS", "FINDUTILS", "DIFFUTILS", "SED", "GREP", "UTIL_LINUX",
    "PROCPS", "UUTILS_PROCPS", "ACL", "HOSTNAME", "SHADOW", "SU", "TAR", "PLOCATE",
]]

def _reference(ctx):
    exe = ctx.file.applet
    script = ctx.actions.declare_file(ctx.label.name)
    # Use the runfiles tree for module discovery, including command_cases.
    ctx.actions.write(script, """#!/bin/sh
set -eu
export PYTHONPATH=tests
exec python3 -B -m {runner} '{exe}' "$@"
""".format(runner = ctx.file.script.basename.removesuffix(".py"), exe = exe.short_path), is_executable = True)
    return [
        DefaultInfo(
            executable = script,
            runfiles = ctx.runfiles(files = [exe, ctx.file.script] + ctx.files.inputs).merge(
                ctx.attr.applet[DefaultInfo].default_runfiles,
            ),
        ),
        RunEnvironmentInfo(inherited_environment = _NIX_ENV),
    ]

_reference_test = rule(
    implementation = _reference,
    test = True,
    attrs = {
        "applet": attr.label(allow_single_file = True, mandatory = True),
        "inputs": attr.label_list(allow_files = True),
        "script": attr.label(allow_single_file = [".py"], mandatory = True),
    },
)

# Utilities covered by the combined sweep's fixed matrices or safe mutations.
_DIFFERENTIAL = (
    "base32 base64 basename basenc cat cksum cp cut dirname echo expand fmt fold " +
    "head ln md5sum mkdir mv readlink rm sha224sum sha256sum sort tac tail tr " +
    "truncate unexpand uniq wc"
).split(" ")

def applet_tests(applets):
    """Expose individual corpus, differential and generated tests."""
    common = [
        "README.md",
        "tests/basic_cases.py",
        "tests/command_cases/__init__.py",
        "tests/commands.py",
        "tests/corpus.py",
        "tests/family_cases.py",
        "tests/implemented_cases.py",
        "tests/known-failures.txt",
        "tests/reference.py",
    ]
    extra = native.glob(["tests/command_cases/*.py"])
    # Explicit runfiles only. The fixture invokes every tool by path.
    _reference_test(
        name = "nixpkgs_hooks_test",
        applet = ":cp",
        script = "tests/nixpkgs_hooks.py",
        inputs = ["tests/reference.py"] + [":" + tool for tool in [
            "chmod", "cut", "dirname", "find", "grep", "install", "ln", "mktemp", "printf",
            "sed", "sort", "stat", "tar", "touch", "xargs",
        ]],
        size = "small",
        tags = ["no-remote-exec", "external"],
    )
    # The regular expression cases use GNU grep as their sole reference.
    _reference_test(
        name = "grep_differential",
        applet = ":grep",
        script = "tests/grep_patterns.py",
        inputs = ["tests/commands.py", "tests/corpus.py", "tests/reference.py"],
        size = "small",
        tags = ["external", "no-remote-exec"],
    )
    tests = []
    differential = [":grep_differential"]
    fuzz = []
    for command in applets:
        target = applet_stem(command)
        binary = ":" + applet_target(command)
        case_file = "tests/command_cases/" + target + ".py"
        inputs = common + ([case_file] if case_file in extra else [])
        tags = ["no-remote-exec"] + ([] if command in _CACHEABLE else ["external"])
        _reference_test(
            name = target + "_test",
            applet = binary,
            script = "tests/bazel_corpus.py",
            inputs = inputs,
            size = "small",
            tags = tags,
        )
        tests.append(":" + target + "_test")
        if command in _DIFFERENTIAL:
            _reference_test(
                name = target + "_differential",
                applet = binary,
                script = "tests/bazel_differential.py",
                inputs = inputs + [
                    "tests/differential.py",
                    "tests/differential-gaps.txt",
                    "tests/filesystem_probes.py",
                    "tests/stream_probes.py",
                    "tests/sweep.py",
                ],
                size = "small",
                tags = tags,
            )
            differential.append(":" + target + "_differential")
        if command in ("base32", "base64", "basenc"):
            _reference_test(
                name = target + "_fuzz",
                applet = binary,
                script = "tests/encoding_fuzz.py",
                inputs = [
                    "tests/commands.py",
                    "tests/corpus.py",
                    "tests/differential.py",
                    "tests/reference.py",
                ],
                size = "medium",
                tags = ["external", "no-remote-exec"],
            )
            fuzz.append(":" + target + "_fuzz")
    native.test_suite(name = "corpus_tests", tests = tests)
    native.test_suite(name = "differential_tests", tests = differential)
    native.test_suite(name = "encoding_fuzz", tests = fuzz)
