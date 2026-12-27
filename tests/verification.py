# SPDX-License-Identifier: Apache-2.0
"""Ask the pinned Lean frontend about named theorems in built lutils modules."""

from collections import Counter, defaultdict
import os
from pathlib import Path
import re
import subprocess
import tempfile

STANDARD = {"propext", "Classical.choice", "Quot.sound"}


def inventory(root):
    theorems = {}
    bindings = defaultdict(set)
    modules = set()
    for path in sorted(root.rglob("*.lean")):
        module = ".".join(path.with_suffix("").parts)
        modules.add(module)
        namespace = []
        for line in path.read_text().splitlines():
            if match := re.match(r"^namespace (\S+)", line):
                namespace.append(match[1])
            elif namespace and line.startswith("end " + namespace[-1]):
                namespace.pop()
            elif match := re.match(r"^(?:public )?(?:theorem|lemma) ([\w.'?!]+)", line):
                name = ".".join([*namespace, match[1]])
                if name in theorems:
                    raise ValueError(f"Duplicate theorem candidate {name}")
                theorems[name] = module
            for symbol in re.findall(r'@\[extern "(lu_\w+)"\]', line):
                bindings[symbol].add(module)
    return theorems, bindings, modules


def check(lean, theorems):
    imports = "".join(f"import {m}\n" for m in sorted(set(theorems.values())))
    names = ",\n    ".join(f"``{name}" for name in theorems)
    probe = "import Lean\n" + imports + """
open Lean
run_cmd do
  let env ← getEnv
  let names : Array Name := #[
    """ + names + """]
  for name in names do
    let some (.thmInfo _) := env.find? name | throwError "expected theorem {name}"
    let axioms ← collectAxioms name
    IO.println s!"evidence {name} {String.intercalate " " (axioms.toList.map toString)}"
"""
    with tempfile.TemporaryDirectory() as directory:
        source = Path(directory, "Evidence.lean")
        source.write_text(probe)
        proc = subprocess.run([lean, source.name], cwd=directory, text=True, stdout=subprocess.PIPE,
                              env={**os.environ, "LEAN_PATH": str(Path("bazel-bin/lib").resolve())})
    if proc.returncode:
        print(proc.stdout)
        proc.check_returncode()
    results = {}
    for line in proc.stdout.splitlines():
        if line.startswith("evidence "):
            _, name, *axioms = line.split()
            results[name] = set(axioms)
    if results.keys() != theorems.keys():
        raise ValueError(f"Incomplete Lean response {results.keys() ^ theorems.keys()}")
    return results


def classify(axioms):
    if "sorryAx" in axioms:
        raise ValueError("Admitted theorem in the verification inventory")
    return "additional assumptions" if axioms - STANDARD else "standard axioms only"


def render(theorems, bindings, modules, results):
    counts = Counter(map(classify, results.values()))
    missing = sorted(modules - set(theorems.values()))
    lines = [
        "## Verification coverage", "",
        f"Lean checked **{len(results)}** named theorems in "
        f"**{len(modules) - len(missing)} of {len(modules)}** source modules.",
        f"- Standard axioms only — **{counts['standard axioms only']}**",
        f"- Additional assumptions, including native evaluation — **{counts['additional assumptions']}**",
        f"- Trusted native bindings — **{len(bindings)}**", "",
        "Counts describe individual statements. Command comparisons and sanitizer runs "
        "provide separate test evidence. No end-to-end proof is implied.", "",
        "<details><summary>Checked statements and transitive axioms</summary>", "",
        "| Module | Theorem | Axioms |", "| --- | --- | --- |",
    ]
    for name, axioms in sorted(results.items()):
        deps = ", ".join(f"`{a}`" for a in sorted(axioms)) or "none"
        lines.append(f"| `{theorems[name]}` | `{name}` | {deps} |")
    lines += ["", "</details>", "", "<details><summary>Assumed FFI contracts</summary>", "",
              "| Native symbol | Lean declarations |", "| --- | --- |"]
    for symbol, users in sorted(bindings.items()):
        lines.append(f"| `{symbol}` | " + ", ".join(f"`{m}`" for m in sorted(users)) + " |")
    lines += ["", "</details>", "", "<details><summary>Modules without an indexed theorem</summary>",
              "", ", ".join(f"`{m}`" for m in missing), "", "</details>"]
    return "\n".join(lines)


if __name__ == "__main__":
    claims, externs, sources = inventory(Path("Lutils"))
    subprocess.run(["bazel", "build", "//:lean_imports"], check=True)
    base = subprocess.check_output(["bazel", "info", "output_base"], text=True).strip()
    stamp = subprocess.check_output(
        ["bazel", "cquery", "@lean//:sdk.sha256", "--output=files"], text=True).strip()
    sdk = Path(base, stamp).parent
    print(render(claims, externs, sources, check(sdk / "bin/lean", claims)))
