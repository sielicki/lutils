# SPDX-License-Identifier: Apache-2.0
"""Run one command's complete reference matrix from its Bazel runfiles."""

import argparse
import os
from pathlib import Path

from corpus import cases, compare_case, run_cases


def detect_mutation(exe: Path, selected, sources: Path) -> str:
    """Require a genuine, observable reference mismatch. Harness faults are errors."""
    if not exe.is_file():
        raise FileNotFoundError(exe)
    for case in selected:
        if case.util != exe.name:
            raise ValueError(f"unexpected command for {exe}: {case.util}")
        signature, detail = compare_case(exe.parent, case, sources)
        if signature:
            return signature
        if detail:
            raise RuntimeError(detail)
    return ""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("applet", type=Path)
    parser.add_argument("--mutant", type=Path, action="append", default=[])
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
    expected = frozenset(line for line in known if line.split("/", 2)[1] == exe.name)
    failures, count = run_cases(exe.parent, selected, Path(sources), known=expected)
    print(f"{exe.name}: {count} cases, {failures} unexpected results")
    if failures or not args.mutant:
        return int(bool(failures))
    if expected:
        parser.error("mutation scoring requires a fully passing reference baseline")
    caught = 0
    for variant in args.mutant:
        signature = detect_mutation(variant.absolute(), selected, Path(sources))
        print(f"{variant.parent.name}: {signature or 'SURVIVED'}")
        caught += bool(signature)
    print(f"{exe.name}: {caught}/{len(args.mutant)} mutants detected")
    return int(caught != len(args.mutant))


if __name__ == "__main__":
    raise SystemExit(main())
