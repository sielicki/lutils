# SPDX-License-Identifier: Apache-2.0
"""One-off source audit. Run on a Linux Actions runner after building //:applets."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import tarfile

apps = Path("bazel-bin/bin").absolute()
env = {**os.environ, "LC_ALL": "C.UTF-8", "TZ": "UTC"}
text = b"alpha\nalpha\nbeta\n"
digest = hashlib.sha256(text).hexdigest().encode()


def probe(name, tool, args, data=b""):
    def run(binary):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "data").write_bytes(text)
            (root / "left").write_bytes(b"x one\n")
            (root / "right").write_bytes(b"x two\n")
            (root / "a").write_bytes(b"a\xff\n")
            (root / "b").write_bytes(b"a\xfe\n")
            (root / "dir").mkdir()
            os.link(root / "data", root / "alias")
            p = subprocess.run([binary, *args], input=data, capture_output=True,
                               cwd=root, timeout=20, env=env)
            effect = ""
            if (root / "-").exists():
                effect = "dash file " + repr((root / "-").read_bytes())
            if (root / "out.tar").exists():
                with tarfile.open(root / "out.tar") as archive:
                    effect = str([(m.name, m.islnk()) for m in archive])
            return [p.returncode, repr(p.stdout[:120]), effect, repr(p.stderr[:110])]

    ref, ours = run(Path("/usr/bin") / tool), run(apps / tool)
    result = {"case": name, "tool": tool, "args": args, "same": ref[:3] == ours[:3],
              "reference": ref, "lutils": ours}
    print("AUDIT " + json.dumps(result), flush=True)


for tool in ("base64", "diff", "sed", "grep", "tar", "xargs"):
    version = subprocess.check_output(["/usr/bin/" + tool, "--version"], env=env)
    print("REFERENCE", version.decode().splitlines()[0], flush=True)

probe("base32-padded", "base32", ["-d"], b"IFBA====\nIFBA====\n")
probe("base64-padded", "base64", ["-d"], b"MTIzNA==MTIzNA==")
probe("base64-short", "base64", ["-d"], b"MTIzNA==MTIzNA")
probe("diff-brief", "diff", ["-q", "a", "b"])
probe("join-line", "join", ["-t", "", "left", "right"])
probe("join-case", "join", ["-i", "left", "right"])
probe("sed-range", "sed", ["-n", "-e", "1d", "-e", "1,3p"], b"1\n2\n3\n4\n")
probe("sed-append", "sed", ["N"], text)
probe("grep-digits", "grep", ["[[:digit:]]"], b"x7\n")
probe("grep-word", "grep", ["-ow", "cat"], b"scatter cat\n")
probe("sha-ignore", "sha256sum", ["-c", "--ignore-missing"],
      digest + b"  data\n" + digest + b"  dir\n")
probe("sha-comment", "sha256sum", ["-c", "--strict"], b"# test\n" + digest + b"  data\n")
probe("uniq-dash", "uniq", ["data", "-"])
probe("uniq-group", "uniq", ["-c", "--group"], text)
probe("numfmt-first", "numfmt", ["--to=iec"], b"1024 2048\n")
probe("numfmt-name", "numfmt", ["--to=iec"], b"1024 labels\n")
probe("xargs-bytes", "xargs", ["-0", "/usr/bin/printf", "%s"], b"a\xff\x00")
probe("xargs-quotes", "xargs", ["/usr/bin/printf", "%s"], b"'one\ntwo'\n")
probe("tar-hardlink", "tar", ["-cf", "out.tar", "data", "alias"])
probe("tar-exclude", "tar", ["-cf", "out.tar", "--exclude=alias", "data", "alias"])
probe("expr-chain", "expr", ["2", "+", "3", "*", "4"])
probe("sum-overflow", "sum", ["-s"], b"\xff" * 16843010)
probe("cut-bytes", "cut", ["-b1", "-n"], "éx\n".encode())
probe("cut-field", "cut", ["-dé", "-f2"], "aéb\n".encode())
probe("cp-parents", "cp", ["--parents", "data", "dir"])
probe("dd-status", "dd", ["status=progress"], text)
