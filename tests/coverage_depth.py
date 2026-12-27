# SPDX-License-Identifier: Apache-2.0
"""Summarize the available conformance corpus without running the commands."""

from dataclasses import dataclass
import os
from pathlib import Path
import re

from corpus import Case, cases, tracked_utilities


@dataclass(frozen=True)
class Depth:
    references: int
    literals: int
    providers: tuple[str, ...]
    validation_candidate: bool


def input_key(case: Case) -> tuple:
    # Ignore observation settings such as output limits and timing assertions.
    return (case.args, case.stdin, case.files, case.dirs, case.links, case.pwd_suffix,
            case.hardlinks, case.modes, case.mtimes_ns)


def summarize(tracked: set[str], corpus: list[Case]) -> dict[str, Depth]:
    by_util = {util: [] for util in tracked}
    for case in corpus:
        by_util[case.util].append(case)

    # Case names and exit codes don't reliably identify validation tests.
    marker = re.compile(r"\b(invalid|missing|nonexistent)\b", re.IGNORECASE)
    depths = {}
    for util, group in by_util.items():
        refs = [case for case in group if case.expected is None]
        literals = {input_key(case) for case in group if case.expected is not None}
        providers = {case.reference or case.family for case in refs}
        marked = bool(refs) and all(any(marker.search(arg) for arg in case.args)
                                    for case in refs)
        depths[util] = Depth(len({input_key(case) for case in refs}), len(literals),
                             tuple(sorted(providers)), marked)
    return depths


def render(depths: dict[str, Depth]) -> str:
    ordered = sorted(depths.items(), key=lambda item: (item[1].references, item[0]))
    missing = [u for u, d in ordered if not d.references and not d.literals]
    literal_only = [u for u, d in ordered if not d.references and d.literals]
    single = sum(d.references == 1 for d in depths.values())
    thin = sum(2 <= d.references <= 4 for d in depths.values())
    validation = [u for u, d in ordered if d.validation_candidate]

    def group(label: str, names: list[str]) -> str:
        suffix = " — " + ", ".join(f"`{name}`" for name in names) if names else ""
        return f"- {label} **{len(names)}**{suffix}"

    lines = [
        "## Reference corpus depth", "",
        f"Across **{len(depths)}** tracked utilities, the corpus defines "
        f"**{sum(d.references for d in depths.values())}** distinct reference inputs "
        f"and **{sum(d.literals for d in depths.values())}** literal inputs.", "",
        group("No corpus cases", missing),
        group("Literal expectations only", literal_only),
        f"- Utilities with one reference input **{single}**",
        f"- Utilities with two to four reference inputs **{thin}**",
        group("Possible validation-only coverage", validation), "",
        "The validation flag means every reference input has an argument containing "
        "the word `invalid`, `missing` or `nonexistent`. Review these for a safe positive case.", "",
        "Counts use arguments, stdin, files, directories, symlinks and PWD once per utility "
        "across locales and providers. They describe available cases before CI selection. "
        "GNU Perl suites, imported uutils tests and standalone checks are excluded.", "",
        "<details><summary>All utilities by reference input count</summary>", "",
        "| Utility | Reference inputs | Literal inputs | Reference providers |",
        "| --- | ---: | ---: | --- |",
    ]
    for util, depth in ordered:
        providers = ", ".join(depth.providers) or "—"
        lines.append(f"| `{util}` | {depth.references} | {depth.literals} | {providers} |")
    return "\n".join([*lines, "", "</details>"])


if __name__ == "__main__":
    sources = Path(os.environ["LUTILS_TEST_SOURCES"])
    print(render(summarize(tracked_utilities(), cases(sources))))
