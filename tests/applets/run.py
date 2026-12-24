"""Run isolated applet smoke scripts in parallel against a built binary."""

from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def check(script: Path) -> bool:
    binary = ROOT / ".lake/build/bin/lutils"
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
    scripts = sorted(HERE.glob("check_*.py"))
    if not scripts:
        sys.exit("No applet checks found")
    with ThreadPoolExecutor(max_workers=4) as workers:
        results = list(workers.map(check, scripts))
    sys.exit(0 if all(results) else 1)
