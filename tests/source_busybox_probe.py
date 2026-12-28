# SPDX-License-Identifier: Apache-2.0
"""Run in the project's Nix environment after building //:applets."""
import json
import os
from pathlib import Path
import stat
import subprocess
import tempfile
import zipfile

apps = Path("bazel-bin/bin").absolute()
busybox = Path(os.environ["LUTILS_BUSYBOX_BIN"]) / "busybox"
available = set(subprocess.check_output([busybox, "--list"], text=True).split())
banner = subprocess.check_output([busybox, "--help"], stderr=subprocess.STDOUT, text=True)
print("REFERENCE", banner.splitlines()[0])
text = b"alpha\nalpha\nbeta\n"


def probe(name, tool, args, data=b""):
    if tool not in available:
        print("ABSENT", name, tool)
        return

    def run(cmd):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "data").write_bytes(text)
            (root / "one").write_bytes(b"{print $1}\n")
            (root / "two").write_bytes(b"{print $2}\n")
            (root / "left").write_bytes(b"b\nc\n")
            (root / "right").write_bytes(b"a\nb\n")
            if tool == "unzip":
                with zipfile.ZipFile(root / "input.zip", "w") as archive:
                    archive.writestr("member", b"kept")
                    archive.writestr("exclude", b"skip")
            p = subprocess.run([*cmd, *args], input=data, capture_output=True, cwd=root,
                               timeout=10, env={**os.environ, "LC_ALL": "C", "TZ": "UTC"})
            effect = []
            for file in ("-", "copy", "saved", "member", "exclude", "out/member", "out/exclude"):
                path = root / file
                if path.is_file():
                    mode = oct(stat.S_IMODE(path.stat().st_mode))
                    try:
                        contents = repr(path.read_bytes()[:60])
                    except PermissionError:
                        contents = "permission denied"
                    effect.append([file, mode, contents])
            return [p.returncode, repr(p.stdout[:120]), str(effect) if effect else "", repr(p.stderr[:110])]

    ref, ours = run([busybox, tool]), run([apps / tool])
    print("AUDIT " + json.dumps({"case": name, "tool": tool, "args": args,
          "same": ref[:3] == ours[:3], "reference": ref, "lutils": ours}), flush=True)


probe("awk-files", "awk", ["-f", "one", "-f", "two"], b"alpha beta\n")
probe("awk-regex", "awk", ["-F", ":+", "{print $2}"], b"alpha::beta\n")
probe("dd-count", "dd", ["iflag=count_bytes", "count=3"], text)
probe("echo-byte", "echo", ["-e", r"\xFF"])
probe("echo-octal", "echo", ["-e", r"\101"])
probe("ed-write", "ed", ["data"], b"w saved\nq\n")
probe("fold-binary", "fold", ["-w", "30"], b"caf\xc3\xa9\xff\n")
probe("fold-width", "fold", ["-3"], text)
probe("grep-fixed", "grep", ["-Fio", "cat"], b"Cat cAt\n")
probe("grep-recursive", "grep", ["-r", "needle"], b"needle\n")
probe("gzip-level", "gzip", ["-1", "-c"], text)
probe("gzip-no-name", "gzip", ["-n", "-c"], text)
probe("hd-extra", "hd", ["-x"], b"ab\n")
probe("install-mode", "install", ["-m", "u+x", "data", "copy"])
probe("od-both", "od", ["-b", "-c"], b"ab\n")
probe("od-name", "od", ["-a"], b"ab\n")
probe("sed-next", "sed", ["N"], text)
probe("sort-boundary", "sort", ["-c", "left", "right"])
probe("sort-sign", "sort", ["-n"], b"+5\n2\n")
probe("strings-fields", "strings", ["-fo", "data"])
probe("sum-bsd", "sum", ["-r", "data"])
probe("sum-both", "sum", ["-rs"], text)
probe("tee-dash", "tee", ["-"], text)
probe("tr-hex", "tr", [r"\x41", "X"], b"Ax41\n")
probe("tr-set", "tr", ["é", "X"], "é\n".encode())
probe("unzip-dir", "unzip", ["-d", "out", "input.zip"])
probe("unzip-skip", "unzip", ["input.zip", "-x", "exclude"])
probe("xxd-offset", "xxd", ["-r"], b"00000002: 4142  AB\n")
probe("xxd-columns", "xxd", ["-p", "-c", "0"], b"a" * 35)
