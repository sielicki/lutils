"""Measure fresh, no-op and one-applet builds on a disposable Actions checkout."""

import os
from pathlib import Path
from statistics import median
import subprocess
import time

BAZEL = ["bazel", "build", "//:applets"]
LAKE = ["lake", "-Kportable=1", "build", "lutils"]


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def measure(command):
    started = time.perf_counter()
    subprocess.run(command, check=True)
    return time.perf_counter() - started


def main():
    if os.environ.get("GITHUB_ACTIONS") != "true" or Path(".lake").exists():
        raise SystemExit("Use the Build times workflow on a fresh GitHub runner")

    # Fetch sources and use the very same release compiler for both builds.
    subprocess.run(["bazel", "fetch", "//:applets"], check=True)
    base = Path(output("bazel", "info", "output_base"))
    lean = base / output("bazel", "cquery", "@lean//:bin/lean", "--output=files")
    os.environ["PATH"] = f"{lean.parent}:{os.environ['PATH']}"
    subprocess.run([lean, "--version"], check=True)
    subprocess.run(["lake", "--version"], check=True)
    subprocess.run(["lake", "-Kportable=1", "env", "true"], check=True)

    rows = []
    rows.append(("Clean", measure(BAZEL), measure(LAKE)))
    directory = Path("bazel-bin/bin")
    multicall = Path(".lake/build/bin/lutils")
    names = output(multicall, "--list").splitlines()
    assert sorted(names) == sorted(p.name for p in directory.iterdir()
                                   if p.is_file() and os.access(p, os.X_OK))
    # Creating an archive calls the native tar functions in both link graphs.
    for cmd in ([directory / "tar"], [multicall, "tar"]):
        data = subprocess.check_output([*cmd, "-cf", "-", "lean-toolchain"], timeout=10)
        contents = subprocess.check_output([*cmd, "-xOf", "-", "lean-toolchain"], input=data, timeout=10)
        assert contents == Path("lean-toolchain").read_bytes(), cmd
    sizes = sum((directory / n).stat().st_size for n in names), multicall.stat().st_size
    rows.append(("No changes (median of 3)", median(measure(BAZEL) for _ in range(3)),
                 median(measure(LAKE) for _ in range(3))))

    source = Path("Lutils/True/Main.lean")
    original = source.read_text()
    assert original.count("return exitOk") == 1
    for cmd in ([directory / "true"], [multicall, "true"]):
        subprocess.run(cmd, check=True)
    try:
        source.write_text(original.replace("return exitOk", "return exitFail"))
        rows.append(("Change true", measure([*BAZEL, "--execution_log_json_file=incremental.json"]),
                     measure(LAKE)))
        for cmd in ([directory / "true"], [multicall, "true"]):
            assert subprocess.run(cmd).returncode == 1, cmd
    finally:
        source.write_text(original)

    summary = [
        "## Linux build times", "",
        "| Build | Bazel, separate executables | Lake, multicall |",
        "| --- | ---: | ---: |",
        *(f"| {label} | {bazel:.3f} s | {lake:.3f} s |" for label, bazel, lake in rows),
        f"| Executable bytes | {sizes[0]:,} | {sizes[1]:,} |", "",
        f"Both builds cover {len(names)} commands. Dependencies were fetched first. "
        "The clean build starts with an empty action cache and a running Bazel server. "
        "The incremental build changes the exit code of true and verifies both products.",
    ]
    print("\n".join(summary))
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as report:
        print("\n".join(summary), file=report)


if __name__ == "__main__":
    main()
