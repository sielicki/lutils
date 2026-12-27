"""Run one command's complete reference matrix from its Bazel runfiles."""

import argparse
import os
from pathlib import Path

from corpus import cases, run_cases


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("applet", type=Path)
    args = parser.parse_args()
    sources = os.environ.get("LUTILS_TEST_SOURCES")
    if not sources:
        parser.error("run inside nix develop for the pinned reference tools and fixtures")
    # Preserve the runfiles path. Its parent contains only this applet.
    exe = args.applet.absolute()
    if not exe.is_file():
        parser.error(f"missing executable {exe}")
    selected = [case for case in cases(Path(sources)) if case.util == exe.name]
    if not selected:
        parser.error(f"no reference cases for {exe.name}")
    known = Path("tests/known-failures.txt").read_text().splitlines()
    failures, count = run_cases(
        exe.parent, selected, Path(sources),
        known=frozenset(line for line in known if line.split("/", 2)[1] == exe.name),
    )
    print(f"{exe.name}: {count} cases, {failures} unexpected results")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
