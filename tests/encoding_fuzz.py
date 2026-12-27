# SPDX-License-Identifier: Apache-2.0
"""Exercise the encoders with seeded binary inputs and replayable comparisons."""

import argparse
import base64
from dataclasses import replace
import json
import os
from pathlib import Path
import random

from corpus import Case
from differential import compare, encode_case, encoding_error, failure_signature, shrink


FORMATS = ("base64", "base64url", "base32", "base32hex", "base16",
           "base2msbf", "base2lsbf", "base58", "z85")
LENGTHS = (1, 2, 3, 4, 5, 7, 8, 9, 55, 56, 57, 58, 75, 76, 77, 255, 256)


def inputs(util: str, seed: int, iterations: int):
    """Rotate through formats, varying alignment, binary content and line wraps."""
    rng = random.Random(f"{util}/{seed}")
    for index in range(iterations):
        fmt = FORMATS[index % len(FORMATS)] if util == "basenc" else util
        size = rng.choice(LENGTHS) if index % 2 else rng.randrange(1, 513)
        if fmt == "z85":
            size = (size + 3) // 4 * 4
        data = rng.randbytes(size)
        width = rng.choice((0, 1, 4, 5, 7, 8, 76, 77))
        flags = ("--" + fmt,) if util == "basenc" else ()
        yield Case("gnu", util, f"{fmt}-{index}", (*flags, "-w", str(width)),
                   stdin=data, locale=("C", "C.UTF-8")[index % 2])


def check(binary: Path, case: Case, output: Path, seed: int, expected=None) -> bytes:
    path = output / f"{case.name}.json"

    def save(problem: str) -> None:
        output.mkdir(parents=True, exist_ok=True)
        encoding = {}
        if expected is not None:
            encoding["original_b64"] = base64.b64encode(expected).decode("ascii")
        record = {"case": encode_case(case), "seed": seed, "result": problem, "encoding": encoding}
        path.write_text(json.dumps(record, indent=2) + "\n")

    try:
        observation = compare(binary, case)
    except (RuntimeError, OSError) as exc:
        save(str(exc))
        raise
    problem = encoding_error(observation, expected)
    if not problem:
        return observation[3][1]
    save(problem)
    if failure_signature(observation):
        small = shrink(binary, case, observation)
        if small != case:
            # Changed inputs no longer have the original round-trip expectation.
            reduced = {"case": encode_case(small), "seed": seed, "result": observation[0]}
            path.with_suffix(".min.json").write_text(json.dumps(reduced, indent=2) + "\n")
    raise RuntimeError(f"{case.util}/{case.name} seed={seed}: {problem}, replay {path}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("applet", type=Path)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--iterations", type=int, default=54)
    args = parser.parse_args()
    exe = args.applet.absolute()
    if args.iterations <= 0 or exe.name not in ("basenc", "base32", "base64"):
        parser.error("choose a supported encoder and a positive iteration count")
    output = Path(os.environ["TEST_UNDECLARED_OUTPUTS_DIR"])
    for case in inputs(exe.name, args.seed, args.iterations):
        encoded = check(exe.parent, case, output, args.seed)
        decode = replace(case, name=case.name + "-decode", stdin=encoded,
                         args=(*case.args[:-2], "-d"))
        check(exe.parent, decode, output, args.seed, expected=case.stdin)
    print(f"{exe.name}: {args.iterations} fuzz round trips passed (seed {args.seed})")


if __name__ == "__main__":
    main()
