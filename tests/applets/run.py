# SPDX-License-Identifier: Apache-2.0
"""Run isolated applet smoke scripts in parallel against standalone binaries."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from functools import partial
import os
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def check(script: Path, *, binary: Path) -> bool:
    try:
        result = subprocess.run(
            [sys.executable, str(script), str(binary)], cwd=ROOT,
            env={**os.environ, "LC_ALL": "C", "TZ": "UTC"},
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120,
        )
    except subprocess.TimeoutExpired:
        print(f"::error file={script.relative_to(ROOT)}::Timeout after 120 seconds")
        return False
    print(f"::group::{script.name} (exit {result.returncode})")
    print(result.stdout.decode(errors="replace"), end="")
    print("::endgroup::")
    return result.returncode == 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", type=Path, default=ROOT / "bazel-bin/bin")
    binary = parser.parse_args().bin.resolve()
    if not binary.is_dir():
        parser.error(f"expected a directory of standalone applets, got {binary}")
    scripts = sorted(HERE.glob("check_*.py"))
    if not scripts:
        sys.exit("No applet checks found")
    with tempfile.TemporaryDirectory(prefix="lutils-driver-") as tmp:
        (Path(tmp) / "bin").symlink_to(binary, target_is_directory=True)
        binary = Path(tmp) / "driver"
        subprocess.run(["cc", HERE / "driver.c", "-o", binary], check=True)
        with ThreadPoolExecutor(max_workers=4) as workers:
            results = list(workers.map(partial(check, binary=binary), scripts))
    sys.exit(0 if all(results) else 1)
