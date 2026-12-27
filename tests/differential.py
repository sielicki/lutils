#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Seeded differential mutation of safe utility inputs against GNU and uutils."""

import argparse
import base64
from dataclasses import replace
import json
import os
from pathlib import Path
import random
import sys

from commands import DEFAULT_BIN, command, resolve_binary
from corpus import Case, cases
from reference import ExecutionTimeout, describe_difference, execute, reference_command

SOURCES = Path(os.environ.get("LUTILS_TEST_SOURCES", "/nonexistent/lutils-test-sources"))
UTILS = {"basename", "dirname", "echo", "cat", "head", "tail", "wc",
         "cut", "tr", "sort", "uniq", "tac", "base32", "base64", "basenc",
         "md5sum", "sha224sum", "sha256sum", "cksum"}
ALPHABET = b"abcXYZ019/._- \n\t\x00\xff\x80\\"


def mutate_bytes(data: bytes, rng: random.Random) -> bytes:
    data = data[:256]
    for _ in range(rng.randint(1, 4)):
        index = rng.randrange(len(data) + 1)
        operation = rng.choice(("insert", "replace", "delete", "duplicate"))
        if operation == "insert":
            data = data[:index] + bytes([rng.choice(ALPHABET)]) + data[index:]
        elif operation == "replace" and index < len(data):
            data = data[:index] + bytes([rng.choice(ALPHABET)]) + data[index+1:]
        elif operation == "delete" and index < len(data):
            data = data[:index] + data[index+1:]
        elif operation == "duplicate" and index < len(data):
            data = data[:index] + data[index:index+min(rng.randint(1, 8), len(data)-index)] + data[index:]
    return data[:256]


def mutate(seed: Case, rng: random.Random) -> Case:
    if seed.util in ("basename", "dirname", "echo"):
        args = list(seed.args)
        if seed.util == "echo" and not args:
            args = ["a"]
        index = len(args) - 1
        # Keep option structure fixed, mutating only a data argument.
        value = args[index].encode("utf-8")
        mutated = mutate_bytes(value, rng).replace(b"\x00", b"_")
        args[index] = mutated.decode("utf-8", errors="replace")
        return replace(seed, args=tuple(args))
    if seed.files:
        files = list(seed.files)
        index = rng.randrange(len(files))
        name, content = files[index]
        files[index] = (name, mutate_bytes(content, rng))
        return replace(seed, files=tuple(files))
    return replace(seed, stdin=mutate_bytes(seed.stdin, rng))


def encode_case(case: Case) -> dict:
    return {"util": case.util, "locale": case.locale, "args": list(case.args),
            "stdin_b64": base64.b64encode(case.stdin).decode("ascii"),
            "files": [[name, base64.b64encode(data).decode("ascii")]
                      for name, data in case.files], "dirs": list(case.dirs),
            "links": [list(link) for link in case.links],
            "hardlinks": list(map(list, case.hardlinks)),
            "modes": list(map(list, case.modes)),
            "mtimes_ns": list(map(list, case.mtimes_ns)),
            "check_mtimes": list(case.check_mtimes)}


def decode_case(record: dict) -> Case:
    return Case("gnu", record["util"], "replay", tuple(record["args"]),
                base64.b64decode(record["stdin_b64"]),
                tuple((name, base64.b64decode(data)) for name, data in record["files"]),
                tuple(record["dirs"]), links=tuple(map(tuple, record.get("links", ()))),
                hardlinks=tuple(map(tuple, record.get("hardlinks", ()))),
                modes=tuple(map(tuple, record.get("modes", ()))),
                mtimes_ns=tuple(map(tuple, record.get("mtimes_ns", ()))),
                check_mtimes=tuple(record.get("check_mtimes", ())),
                locale=record.get("locale", "C"))


def consensus_gaps(gnu: tuple, uutils: tuple, actual: tuple) -> tuple[str, ...]:
    """Different diagnostics must not hide agreement on status, output or a file tree."""
    fields = ("status", "stdout", "stderr", "filesystem")
    return tuple(name for name, a, b, c in zip(fields, gnu, uutils, actual)
                 if a == b and a != c)


def compare(binary: Path, case: Case) -> tuple[str, tuple | None, tuple | None, tuple | None]:
    try:
        gnu = execute(reference_command("gnu", case.util), case)
        uutils = execute(reference_command("uutils", case.util), case)
    except ExecutionTimeout:
        return "reference timeout", None, None, None
    try:
        actual = execute(command(binary, case.util), case)
    except ExecutionTimeout:
        return "lutils timeout", gnu, uutils, None
    for label, result in (("GNU", gnu), ("uutils", uutils), ("lutils", actual)):
        if isinstance(result[0], int) and result[0] < 0:
            raise RuntimeError(f"{case.util}/{case.name}: {label} killed by signal {-result[0]}")
    if gnu != uutils:
        return "reference disagreement", gnu, uutils, actual
    return ("pass" if actual == gnu else "lutils mismatch"), gnu, uutils, actual


def encoding_error(observation, expected: bytes | None) -> str:
    """Generated encoding cases require three successful, identical results."""
    result, gnu, uutils, actual = observation
    if result == "reference disagreement":
        return f"{result}: {describe_difference(gnu, uutils)}"
    if result == "lutils mismatch":
        return f"{result}: {describe_difference(gnu, actual)}"
    if result != "pass":
        return result
    if actual[0] != 0:
        return f"unexpected exit status {actual[0]}"
    if expected is not None and actual[1] != expected:
        return "decoded bytes differ from original input"
    return ""


def failure_signature(observation):
    """Keep the same agreed fields, reference split and exit statuses while shrinking."""
    result, gnu, uutils, actual = observation
    if result.endswith("timeout"):
        return None
    fields = consensus_gaps(gnu, uutils, actual)
    if not fields:
        return None
    return result, fields, gnu[0], uutils[0], actual[0]


def shrink(binary: Path, case: Case, observation, *, budget: int = 48) -> Case:
    """Try deleting progressively smaller chunks without changing invocation or paths."""
    signature = failure_signature(observation)
    if signature is None:
        return case
    # One budget for all streams. Always start with the original observation
    # and only advance to a candidate we have actually reproduced.
    for index in range(-1, len(case.files)):
        data = case.stdin if index < 0 else case.files[index][1]
        size = len(data)
        while size:
            offset = 0
            while offset < len(data):
                if budget <= 0:
                    return case
                smaller = data[:offset] + data[offset + size:]
                if index < 0:
                    trial = replace(case, stdin=smaller)
                else:
                    files = list(case.files)
                    files[index] = (files[index][0], smaller)
                    trial = replace(case, files=tuple(files))
                budget -= 1
                if failure_signature(compare(binary, trial)) == signature:
                    data, case = smaller, trial
                else:
                    offset += size
            size //= 2
    return case


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", type=Path, default=DEFAULT_BIN,
                        help="directory of standalone applets")
    parser.add_argument("--no-build", action="store_true")
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument("--iterations", type=int, default=100)
    parser.add_argument("--util", action="append", choices=sorted(UTILS))
    parser.add_argument("--locale", action="append",
                        help="limit mutation seeds to a locale; repeat to select several")
    parser.add_argument("--save-dir", type=Path, help="write replayable mismatch cases here")
    parser.add_argument("--replay", type=Path, help="run one saved case")
    parser.add_argument("--minimize", action="store_true",
                        help="also shrink saved stdin and file mismatches (48 trials each)")
    args = parser.parse_args()
    if args.minimize and not args.save_dir:
        parser.error("--minimize requires --save-dir")
    if args.iterations < 1:
        parser.error("iterations must be positive")
    if not SOURCES.is_dir():
        parser.error("run inside `nix develop`")
    binary = resolve_binary(parser, args)
    encoding = None
    if args.replay:
        record = json.loads(args.replay.read_text())
        encoding = record.get("encoding")
        args.seed = record.get("seed", args.seed)
        selected = [(record.get("iteration", 0), decode_case(record["case"]))]
    else:
        chosen = set(args.util or UTILS)
        seeds = [c for c in cases(SOURCES, locales=tuple(args.locale or ("C", "C.UTF-8")))
                 if c.family == "gnu" and c.util in chosen
                 and c.expected is None and not c.dirs]
        if not seeds:
            parser.error("no eligible seed cases")
        rng = random.Random(args.seed)
        selected = [(index, mutate(rng.choice(seeds), rng)) for index in range(args.iterations)]
    totals = {"pass": 0, "lutils mismatch": 0,
              "lutils timeout": 0, "reference disagreement": 0,
              "reference timeout": 0}
    details = []
    shared_mismatches = 0
    for index, case in selected:
        observation = compare(binary, case)
        result, gnu, uutils, actual = observation
        if encoding is not None:
            original = encoding.get("original_b64")
            expected = base64.b64decode(original, validate=True) if original is not None else None
            problem = encoding_error(observation, expected)
            if problem and not failure_signature(observation):
                print(f"{case.util}: {problem}")
                return 1
        totals[result] += 1
        if result != "pass":
            gaps = ()
            if result.endswith("timeout"):
                comparison = "process exceeded the execution timeout"
            else:
                gaps = consensus_gaps(gnu, uutils, actual)
                comparison = describe_difference(gnu, uutils if gnu != uutils else actual)
                if gnu != uutils and gaps:
                    shared_mismatches += 1
                    comparison += f"; lutils disagrees with both on {', '.join(gaps)}"
            details.append(f"{index}: {case.util} [{case.locale}] {case.args!r}: "
                           f"{result}; {comparison}")
            if args.save_dir and (gaps or result.endswith("timeout")):
                args.save_dir.mkdir(parents=True, exist_ok=True)
                target = args.save_dir / f"seed-{args.seed}-case-{index}-{case.util}.json"
                record = {"seed": args.seed, "iteration": index, "case": encode_case(case)}
                if encoding is not None:
                    record["encoding"] = encoding
                target.write_text(json.dumps(record, indent=2) + "\n")
                if args.minimize:
                    reduced = shrink(binary, case, observation)
                    if reduced != case:
                        # A reduced input tests only the consensus mismatch.
                        record.pop("encoding", None)
                        record["case"] = encode_case(reduced)
                        target.with_suffix(".min.json").write_text(json.dumps(record, indent=2) + "\n")
    print(f"seed {args.seed}: {totals['pass']} passed; "
          f"{totals['lutils mismatch']} lutils mismatches; "
          f"{totals['lutils timeout']} lutils timeouts; "
          f"{totals['reference disagreement']} GNU/uutils disagreements "
          f"({shared_mismatches} with mismatches on shared fields); "
          f"{totals['reference timeout']} reference timeouts")
    for detail in details[:20]:
        print(detail)
    if len(details) > 20:
        print(f"... {len(details)-20} more differences omitted")
    return int(bool(shared_mismatches or totals["lutils mismatch"] or totals["lutils timeout"]
                    or totals["reference timeout"]))


if __name__ == "__main__":
    sys.exit(main())
