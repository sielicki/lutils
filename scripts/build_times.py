# SPDX-License-Identifier: Apache-2.0
"""Measure fresh, no-op and one-applet builds on a disposable Actions checkout."""

import os
from pathlib import Path
from statistics import median
import subprocess
import time


def measure(*flags):
    started = time.perf_counter()
    subprocess.run(["bazel", "build", "//:applets", *flags], check=True)
    return time.perf_counter() - started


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
    print("\n".join(summary))
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as report:
        print("\n".join(summary), file=report)


if __name__ == "__main__":
    main()
