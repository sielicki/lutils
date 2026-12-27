# SPDX-License-Identifier: Apache-2.0
"""Compile deliberately wrong implementations separately from the release graph."""

load(":lean.bzl", "lean_mutant")

# Each change targets one line in Lutils.Shared.BaseCommand. If an edit goes
# stale the unchanged variant survives, which also fails the test.
_CODEC_EDITS = {
    "StandardAsUrl": ('"--base64" => some (.power .base64)', '"--base64" => some (.power .base64url)'),
    "UrlAsStandard": (".power .base64url)", ".power .base64)"),
    "HexAsBase32": (".power .base32hex)", ".power .base32)"),
    "ReverseBitOrder": (".power .base2msbf)", ".power .base2lsbf)"),
}
_OPTION_EDITS = {
    "WrapAt75": ("wrapColumns : Nat := 76", "wrapColumns : Nat := 75"),
    "RejectGarbage": ("ignoreGarbage := true", "ignoreGarbage := false"),
}

def _mutation(ctx):
    suite = ctx.attr.baseline
    script = ctx.actions.declare_file(ctx.label.name)
    args = ["--mutant='" + exe.short_path + "'" for exe in ctx.files.variants]
    ctx.actions.write(
        script,
        "#!/bin/sh\nexec './{}' {}\n".format(ctx.executable.baseline.short_path, " ".join(args)),
        is_executable = True,
    )
    return [
        DefaultInfo(
            executable = script,
            runfiles = ctx.runfiles(files = ctx.files.variants).merge(suite[DefaultInfo].default_runfiles),
        ),
        suite[RunEnvironmentInfo],
    ]

_mutation_test = rule(
    implementation = _mutation,
    test = True,
    attrs = {
        "baseline": attr.label(executable = True, cfg = "target", mandatory = True),
        "variants": attr.label_list(mandatory = True, allow_empty = False),
    },
)

def encoding_mutations(modules, applets, bindings):
    """Reuse each command's exact test inputs and require every variant to be caught."""
    tests = []
    for command in ["basenc", "base32", "base64"]:
        variants = []
        edits = _CODEC_EDITS if command == "basenc" else _OPTION_EDITS
        for change, (before, after) in edits.items():
            name = command + change
            lean_mutant(
                name = name,
                modules = modules,
                applets = applets,
                bindings = bindings,
                command = command,
                module = "Lutils.Shared.BaseCommand",
                before = before,
                after = after,
            )
            variants.append(":" + name)
        _mutation_test(
            name = command + "_mutation",
            baseline = ":" + command + "_test",
            variants = variants,
            size = "medium",
            tags = ["no-remote-exec"],
        )
        tests.append(":" + command + "_mutation")
    native.test_suite(name = "mutation_tests", tests = tests)
