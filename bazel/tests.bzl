"""Run the reference corpus one executable at a time in the pinned Nix shell."""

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
    "GNU", "UUTILS", "FINDUTILS", "DIFFUTILS", "SED", "GREP", "UTIL_LINUX",
    "PROCPS", "UUTILS_PROCPS", "ACL", "HOSTNAME", "SHADOW", "SU", "TAR", "PLOCATE",
]]

def _reference(ctx):
    exe = ctx.file.applet
    script = ctx.actions.declare_file(ctx.label.name)
    # Use the runfiles tree for module discovery, including command_cases.
    ctx.actions.write(script, """#!/bin/sh
set -eu
export PYTHONPATH=tests
exec python3 -B -m bazel_corpus '{exe}' "$@"
""".format(exe = exe.short_path), is_executable = True)
    return [
        DefaultInfo(
            executable = script,
            runfiles = ctx.runfiles(files = [exe] + ctx.files.inputs),
        ),
        RunEnvironmentInfo(inherited_environment = _NIX_ENV),
    ]

_reference_test = rule(
    implementation = _reference,
    test = True,
    attrs = {
        "applet": attr.label(allow_single_file = True, mandatory = True),
        "inputs": attr.label_list(allow_files = True),
    },
)

def applet_tests(applets):
    """Expose //:NAME_test and //:corpus_tests independently of the full gate."""
    common = [
        "README.md",
        "tests/basic_cases.py",
        "tests/bazel_corpus.py",
        "tests/command_cases/__init__.py",
        "tests/commands.py",
        "tests/corpus.py",
        "tests/family_cases.py",
        "tests/implemented_cases.py",
        "tests/known-failures.txt",
        "tests/reference.py",
    ]
    extra = native.glob(["tests/command_cases/*.py"])
    tests = []
    for command in applets:
        target = "bracket" if command == "[" else command
        case_file = "tests/command_cases/" + target + ".py"
        name = target + "_test"
        _reference_test(
            name = name,
            applet = ":" + target,
            inputs = common + ([case_file] if case_file in extra else []),
            size = "small",
            tags = ["no-remote-exec"] + ([] if command in _CACHEABLE else ["external"]),
        )
        tests.append(":" + name)
    native.test_suite(name = "corpus_tests", tests = tests)
