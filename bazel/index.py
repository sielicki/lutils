"""Emit stable Starlark metadata for this project's Lean import conventions."""

from pathlib import Path
import re
import sys


def header(text):
    """Skip header comments (including nested ones) and collect one import per line."""
    imports = []
    module = False
    depth = 0
    for line in text.splitlines():
        while depth or line.lstrip().startswith("/-"):
            match = re.search(r"/-|-/", line)
            if not match:
                break
            depth += 1 if match[0] == "/-" else -1
            line = line[match.end():]
        if depth:
            continue
        words = line.partition("--")[0].split()
        if not words or words == ["prelude"]:
            continue
        if words == ["module"]:
            module = True
        elif "import" in words:
            name = words[words.index("import") + 1:]
            if name and name[0] == "all":
                name.pop(0)
            if len(name) != 1:
                raise ValueError(f"unsupported Lean import {line!r}")
            if name[0].split(".")[0] not in {"Init", "Lean", "Std"}:
                imports.append(name[0])
        else:
            break
    return sorted(set(imports)), module


def index(roots):
    modules, applets = {}, {}
    for root in roots:
        local = root.is_absolute()
        directory = root if local else root / root
        files = sorted(directory.rglob("*.lean"))
        if not local:
            files.append(directory.with_suffix(".lean"))
        for file in files:
            rel = file.relative_to(directory.parent)
            name = ".".join(rel.with_suffix("").parts)
            text = file.read_text(encoding="utf-8")
            imports, module = header(text)
            modules[name] = (imports, module, '@[extern "lu_' in text)
            if local and file.name == "Main.lean":
                match = re.search(r'^abbrev (\w+Applet) := AppletTag "([a-z0-9]+|\[)" ', text, re.M)
                if not match or match[2] in applets:
                    raise ValueError(f"missing or duplicate applet registration in {rel}")
                applets[match[2]] = (name, match[1])
    return modules, applets


if __name__ == "__main__":
    modules, applets = index(map(Path, sys.argv[1:]))
    print("MODULES =", repr(modules))
    print("APPLETS =", repr(dict(sorted(applets.items()))))
