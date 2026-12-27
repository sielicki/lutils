# SPDX-License-Identifier: Apache-2.0
"""Compare bounded option matrices and seeded mutations with GNU and uutils."""

import argparse
from collections import Counter, defaultdict
from dataclasses import replace
import json
from pathlib import Path
import random

from commands import DEFAULT_BIN
from corpus import Case, cases, permute_locales
from differential import SOURCES, UTILS, compare, consensus_gaps, encode_case, mutate
from filesystem_probes import filesystem_probes
from reference import describe_difference
from stream_probes import stream_probes


def mutations(corpus: list[Case], seed: int, count: int) -> list[Case]:
    """Give each command and locale an independent, equally sized sample."""
    groups = defaultdict(list)
    for c in corpus:
        if (c.family == "gnu" and c.util in UTILS and c.expected is None
                and not c.dirs and not c.links and c.output_limit is None
                and len(c.stdin) + sum(len(data) for _, data in c.files) <= 4096):
            groups[c.util, c.locale].append(c)
    out = []
    for (util, locale), group in sorted(groups.items()):
        rng = random.Random(f"{seed}/{util}/{locale}")
        for index in range(count):
            case = mutate(rng.choice(group), rng)
            out.append(replace(case, name=f"mutation-{index}-{case.name}"))
    return out


def classify(result, gnu, uutils, actual):
    if result == "pass" or result.endswith("timeout"):
        return result, ""
    if result == "reference disagreement":
        match = "GNU" if actual == gnu else "uutils" if actual == uutils else "neither"
        detail = "GNU vs uutils: " + describe_difference(gnu, uutils)
        if match == "neither":
            detail += "; GNU vs lutils: " + describe_difference(gnu, actual)
        return f"references split (matches {match})", detail
    return result, describe_difference(gnu, actual)


def sweep(binary: Path, selected: list[Case], output: Path, known: set[str]) -> int:
    if not selected:
        raise ValueError("empty differential sweep")
    output.mkdir(parents=True, exist_ok=True)
    totals = Counter()
    seen = set()
    gaps = set()
    timeouts = 0
    for index, case in enumerate(selected):
        name = case.name.removeprefix(case.util + "-")
        key = f"{case.util}/{name} [{case.locale}]"
        if key in seen:
            raise ValueError(f"duplicate probe {key}")
        seen.add(key)
        result, gnu, uutils, actual = compare(binary, case)
        category, detail = classify(result, gnu, uutils, actual)
        totals[category] += 1
        if result == "pass":
            continue
        if result.endswith("timeout"):
            timeouts += 1
        elif changed := consensus_gaps(gnu, uutils, actual):
            gaps.add(f"{key} {','.join(changed)}")
        print(f"{key} {case.args!r} {category} {detail}")
        record = {"case": encode_case(case), "name": case.name,
                  "result": category, "detail": detail}
        path = output / f"{index:04}-{case.util}.json"
        path.write_text(json.dumps(record, indent=2) + "\n")

    (output / "gaps.txt").write_text("".join(f"{g}\n" for g in sorted(gaps)))
    new = sorted(gaps - known)
    stale = sorted(known - gaps)
    summary = ["### GNU and uutils comparisons", "",
               f"{len(seen)} probes across {len({c.util for c in selected})} utilities.", ""]
    summary.extend(f"- {n} {label}" for label, n in sorted(totals.items()))
    by_util = Counter(gap.split("/", 1)[0] for gap in sorted(gaps))
    summary.extend(["", f"**{len(gaps)} probes with a difference on an agreed field**", "",
                    ", ".join(f"`{u}` ({n})" for u, n in by_util.most_common())
                    or "No differences."])
    for label, items in (("New differences", new), ("Stale expectations", stale)):
        if items:
            summary.extend(["", f"**{label}**", ""])
            summary.extend(f"- {item}" for item in items[:20])
    print("\n".join(summary))
    (output / "summary.md").write_text("\n".join(summary) + "\n")
    return int(bool(new or stale or timeouts))


def probes(sources: Path) -> list[Case]:
    selected = permute_locales(stream_probes() + filesystem_probes())
    selected.extend(mutations(cases(sources), seed=42, count=4))
    return selected


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", type=Path, default=DEFAULT_BIN,
                        help="directory of standalone applets")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--known", type=Path, help="reviewed consensus differences")
    args = parser.parse_args()
    selected = probes(SOURCES)
    known = set(args.known.read_text().splitlines()) if args.known else set()
    return sweep(args.bin.resolve(), selected, args.output, known)


if __name__ == "__main__":
    raise SystemExit(main())
