# SPDX-License-Identifier: Apache-2.0
"""Measure fresh, no-op and one-applet builds on a disposable Actions checkout."""

import os
from pathlib import Path
from statistics import median
import subprocess
from tempfile import TemporaryDirectory
import time


def measure(*flags):
    started = time.perf_counter()
    subprocess.run(["bazel", "build", "//:applets", *flags], check=True)
    return time.perf_counter() - started


def index_timings():
    """Compare the same frontend invocation with and without editor metadata."""
    subprocess.run(["bazel", "build", "//bazel:lean", "//:lean_ide"], check=True)
    env = {**os.environ, "LEAN_PATH": "bazel-bin/lib"}
    yield "### Lean frontend timings on the same runner"
    yield ""
    yield "Each column gives the median of four runs. Each pair alternates which mode goes first."
    yield ""
    yield "| Module | Without index | With index | Index size |"
    yield "| --- | ---: | ---: | ---: |"
    with TemporaryDirectory() as tmp:
        stem = Path(tmp) / "Main"
        index = stem.with_suffix(".ilean")
        for module in ("True", "Cat", "Sed", "Tar"):
            src = f"Lutils/{module}/Main"
            command = [
                "bazel-bin/bazel/lean", "-j1", f"--setup=bazel-bin/ir/{src}.setup.json",
                "-o", stem.with_suffix(".olean"), "-c", stem.with_suffix(".c"),
            ]
            plain, indexed = [], []
            for order in [(False, True), (True, False)] * 2:
                for enabled in order:
                    index.unlink(missing_ok=True)
                    extra = ["-i", index] if enabled else []
                    start = time.perf_counter()
                    subprocess.run([*command, *extra, src + ".lean"], check=True, env=env)
                    (indexed if enabled else plain).append(time.perf_counter() - start)
                    if enabled:
                        size = index.stat().st_size
                        assert size > 0
            yield f"| {module} | {median(plain):.3f} s | {median(indexed):.3f} s | {size:,} B |"


def main():
    if os.environ.get("GITHUB_ACTIONS") != "true":
        raise SystemExit("Use the Build times workflow on a fresh GitHub runner")

    subprocess.run(["bazel", "fetch", "//:applets"], check=True)
    clean = measure()
    directory = Path("bazel-bin/bin")
    binaries = [p for p in directory.iterdir() if p.is_file() and os.access(p, os.X_OK)]
    subprocess.run(["python3", "tests/standalone.py"], check=True)
    archive = subprocess.check_output([directory / "tar", "-cf", "-", "README.md"], timeout=10)
    contents = subprocess.check_output([directory / "tar", "-xOf", "-", "README.md"],
                                       input=archive, timeout=10)
    assert contents == Path("README.md").read_bytes()
    noop = median(measure() for _ in range(3))

    source = Path("Lutils/True/Main.lean")
    original = source.read_text()
    assert original.count("return exitOk") == 1
    subprocess.run([directory / "true"], check=True)
    try:
        source.write_text(original.replace("return exitOk", "return exitFail"))
        edited = measure("--execution_log_json_file=incremental.json")
        assert subprocess.run([directory / "true"]).returncode == 1
    finally:
        source.write_text(original)

    summary = [
        "## Bazel build times on Linux", "",
        "| Build | Elapsed |",
        "| --- | ---: |",
        f"| Clean | {clean:.3f} s |",
        f"| No changes (median of 3) | {noop:.3f} s |",
        f"| Change true | {edited:.3f} s |", "",
        f"The {len(binaries)} executables total {sum(p.stat().st_size for p in binaries):,} bytes. "
        "The clean build starts with prefetched dependencies and a running Bazel server. "
        "The incremental build changes and verifies the exit code of true.",
    ]
    summary.extend(["", *index_timings()])
    print("\n".join(summary))
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as report:
        print("\n".join(summary), file=report)


if __name__ == "__main__":
    main()
