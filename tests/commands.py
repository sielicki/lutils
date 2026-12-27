"""Select a standalone executable or the legacy multicall invocation."""

import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_BIN = ROOT / "bazel-bin/bin"


def resolve_binary(parser, args) -> Path:
    if not args.no_build and args.bin == DEFAULT_BIN:
        subprocess.run(["bazel", "build", "//:applets"], cwd=ROOT, check=True)
    path = args.bin.resolve()
    if not (path.is_file() or path.is_dir()):
        parser.error(f"binary or applet directory does not exist: {path}")
    return path


def command(binary: Path, util: str) -> list[str]:
    if not util or "/" in util or util in (".", ".."):
        raise ValueError(f"invalid applet name {util!r}")
    if binary.is_dir():
        return [str(binary / util)]
    return [str(binary), util]


def registered_utilities(binary: Path) -> set[str]:
    if binary.is_dir():
        names = {path.name for path in binary.iterdir()
                 if path.is_file() and os.access(path, os.X_OK)}
        # Bazel can mark runfiles metadata executable when a binary is
        # built directly. Only ignore sidecars of an actual command.
        sidecars = {name + suffix for name in names
                    for suffix in (".repo_mapping", ".runfiles_manifest")}
        return names - sidecars
    return set(subprocess.check_output([str(binary), "--list"], text=True).splitlines())
