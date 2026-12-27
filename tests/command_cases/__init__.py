# SPDX-License-Identifier: Apache-2.0
"""Additional reference inputs, kept in one module per utility."""

from importlib import import_module
from pathlib import Path

from corpus import Case


def busybox(util: str, name: str, args=(), **fixtures) -> Case:
    """Compare an applet to the BusyBox binary from the pinned Nix shell."""
    return Case("behavior", util, name, tuple(args), reference="busybox", **fixtures)


def coreutils(util: str, name: str, args=(), **fixtures) -> list[Case]:
    """Run the same invocation independently against both pinned providers."""
    return [Case(family, util, name, tuple(args), **fixtures)
            for family in ("gnu", "uutils")]


def extend_corpus(existing: list[Case]) -> list[Case]:
    """Keep existing baselines and prevent ambiguity in CI failure labels."""
    out = existing.copy()
    seen = {(case.family, case.util, case.name) for case in existing}
    for path in sorted(Path(__file__).parent.glob("*.py")):
        if path.name.startswith("_"):
            continue
        util = {"bracket": "[", "double_bracket": "[["}.get(path.stem, path.stem)
        cases = import_module(f"{__name__}.{path.stem}").CASES
        if not cases:
            raise ValueError(f"{path.name}: no reference cases")
        for case in cases:
            if case.util != util:
                raise ValueError(f"{path.name}: unexpected utility {case.util}")
            key = (case.family, case.util, case.name)
            if key in seen:
                raise ValueError(f"{path.name}: duplicate case {'/'.join(key)}")
            seen.add(key)
            out.append(case)
    return out
