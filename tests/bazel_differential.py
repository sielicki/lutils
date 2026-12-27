# SPDX-License-Identifier: Apache-2.0
"""Run the same known-difference gate as CI against one applet."""

import argparse
import os
from pathlib import Path

from differential import SOURCES
from sweep import probes, sweep


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("applet", type=Path)
    args = parser.parse_args()
    exe = args.applet.absolute()
    selected = [case for case in probes(SOURCES) if case.util == exe.name]
    known = Path("tests/differential-gaps.txt").read_text().splitlines()
    return sweep(exe.parent, selected, Path(os.environ["TEST_UNDECLARED_OUTPUTS_DIR"]),
                 {line for line in known if line.startswith(exe.name + "/")})


if __name__ == "__main__":
    raise SystemExit(main())
