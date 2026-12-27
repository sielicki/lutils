# SPDX-License-Identifier: Apache-2.0
"""Explore opt-in, bounded upstream examples outside the gating corpus."""

from collections import Counter
from io import BytesIO
import json
import os
from pathlib import Path
import shlex
import subprocess
import tarfile
import tempfile
import zipfile

from commands import DEFAULT_BIN, command
from corpus import Case, cases, implemented_utilities
from reference import ExecutionTimeout, REFERENCE_ENV, describe_difference, execute, reference_command


def zip_fixture():
    data = BytesIO()
    with zipfile.ZipFile(data, "w") as archive:
        archive.writestr(zipfile.ZipInfo("item", (2000, 1, 1, 0, 0, 0)), b"abc\n")
    return data.getvalue()


def copy_attrs(source, args):
    """Exercise real xattrs independently of the harness's ACL-only snapshot."""
    key = "user.audit"
    with tempfile.TemporaryDirectory(prefix="copy-attrs-") as tmp:
        root = Path(tmp)
        src, dst = root / "src", root / "dst"
        src.write_bytes(b"payload\n")
        os.setxattr(src, key, b"preserve-me")
        prep = subprocess.run([*reference_command("acl", "setfacl"), "-m", "u:12345:r--", "src"],
                              cwd=root, capture_output=True, timeout=4)
        if prep.returncode or "system.posix_acl_access" not in os.listxattr(src):
            raise RuntimeError("ACL setup unavailable")
        result = subprocess.run([*source, *args], cwd=root, capture_output=True, timeout=4,
                                env={**os.environ, "LC_ALL": "C"})
        attrs = {}
        if dst.exists():
            for name in (key, "system.posix_acl_access"):
                attrs[name] = (name in os.listxattr(dst) and
                               os.getxattr(dst, name) == os.getxattr(src, name))
        return result.returncode, result.stdout, result.stderr, attrs


def metadata_cases():
    for option in ("-a", "-p", "--preserve=mode", "--preserve=all", "--preserve=xattr"):
        args = [option, "src", "dst"]
        row = dict(provider="gnu", util="cp", args=shlex.join(args), fixture="xattr and access ACL")
        try:
            ref = reference_command("gnu", "cp")
            local = command(DEFAULT_BIN.resolve(), "cp")
            expected = copy_attrs(ref, args)
            actual = copy_attrs(local, args)
            if expected[0]:
                yield dict(row, category="reference status", reason=repr(expected))
            elif expected == actual:
                yield dict(row, category="match")
            elif expected != copy_attrs(ref, args) or actual != copy_attrs(local, args):
                yield dict(row, category="unstable")
            else:
                fields = [key for key, a, b in zip(("status", "stdout", "stderr", "xattrs"), expected, actual)
                          if a != b]
                category = "different status" if actual[0] else "same status, different files"
                yield dict(row, category=category, fields=fields, upstream=repr(expected),
                           lutils=repr(actual), detail="Compared user.audit and system.posix_acl_access")
        except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
            yield dict(row, category="unavailable", reason=str(error))


def examples():
    rows = []

    def add(util, *samples, provider="gnu", stdin=b"", status=0, **fixture):
        for sample in samples:
            args = tuple(shlex.split(sample))
            rows.append((Case(provider, util, sample, args, stdin=stdin, **fixture), status))

    # Filesystem operations stay inside a fresh fixture for each execution.
    pair = (("src", b"new\n"), ("dst", b"old\n"))
    times = (("src", 1600000000000000000), ("dst", 1700000000000000000))
    for util in ("cp", "mv"):
        add(util, "-n src dst", "-u src dst", "--update=none src dst", "-b src dst",
            "--backup=numbered src dst", "-b -S .bak src dst", "-v src dst",
            "-T src dst", files=pair, mtimes_ns=times)
        add(util, "-t dir a b", "--target-directory=dir a b",
            files=(("a", b"x"), ("b", b"y")), dirs=("dir",))
    add("cp", "--attributes-only src out", "--preserve=mode src out",
        "--reflink=never src out", "--sparse=always src out", "-l src out",
        "-s src out", "--no-preserve=mode src out", files=pair, modes=(("src", 0o751),))
    add("cp", "--parents lib/a out", "-a lib out", "-R --no-dereference lib out",
        files=(("lib/a", b"x"),), links=(("lib/b", "a"),), dirs=("out",))
    add("cp", "--remove-destination src dst", files=pair, hardlinks=(("alias", "dst"),))
    add("mv", "--exchange -T src dst", "--no-copy src dst", files=pair)
    add("install", "-C src dst", "-b src dst", "-Dv src sub/new",
        "-D -t sub/dir src", "--mode=0640 src out", "-m u=rw,g=r src out",
        "--compare src dst", files=pair)
    add("install", "-p src out", files=pair, mtimes_ns=times, check_mtimes=("out",))
    add("ln", "-sr src sub/link", "-s --relative src sub/link", "-s -t sub src",
        "-sTv src new", "-b src dst", "-f --backup=numbered src dst", files=pair, dirs=("sub",))
    add("mkdir", "-vp a/b", "-m u=rwx,go= tree", "--mode=750 path", "--parents a/b/c")
    add("rmdir", "--ignore-fail-on-non-empty tree", "-pv a/b", files=(("tree/f", b""),), dirs=("a/b",))
    add("chmod", "--reference=src dst", "-v 600 dst", "-c 600 dst", "--changes +x dst",
        files=pair, modes=(("src", 0o750), ("dst", 0o640)))
    add("chmod", "-R a+X tree", "-R u=rwX,go=rX tree", files=(("tree/f", b"a"),),
        modes=(("tree", 0o700), ("tree/f", 0o600)))
    add("touch", "-r src dst", "--reference=src dst", "-d @946684800 dst",
        "-t 200001010000 dst", "-a dst", "--time=atime dst",
        files=pair, mtimes_ns=times, check_mtimes=("dst",))
    add("truncate", "-s +2 dst", "-s -1 dst", "-r src dst", "--reference=src dst",
        "-s '<2' dst", "-s '%3' dst", "--io-blocks -s 1 dst",
        files=(("src", b"abc"), ("dst", b"abcde")))
    add("rm", "-v dst", "--interactive=never dst", "--one-file-system -r dir", "-d dir",
        "--preserve-root=all -r dir", files=pair, dirs=("dir",))
    add("realpath", "--relative-to=tree tree/lib/file", "--relative-base=tree tree/lib/file",
        "-s tree/link", "-L tree/link/..", "-P tree/link/..", "-m missing/a/b", "-z tree",
        files=(("tree/lib/file", b"data"),), links=(("tree/link", "lib"),))
    add("readlink", "-n link", "-z link", "-v link", "--canonicalize-missing missing/file",
        files=pair, links=(("link", "src"),))
    add("stat", "--printf='%a %s\\n' src", "-c '%F:%s' src", "-Lc '%s' symlink",
        "-c '%N' symlink", files=pair, links=(("symlink", "src"),))
    files = (("tree/a2", b"alpha"), ("tree/a10", b"b"), ("tree/.hidden", b"abc"),
             ("tree/sub/z.log", b"data"), ("tree/b~", b""), ("tree/a b", b"2"))
    add("ls", "-1v tree", "-1S tree", "-1X tree", "-1F tree", "-1p tree", "-1B tree",
        "-1 --hide='a*' tree", "-1 --ignore='a*' tree", "-1 --group-directories-first tree",
        "-1 --quoting-style=shell-always tree", "--zero tree", "-1R tree", "-1A tree", files=files)
    add("du", "-ab tree", "-b -d 1 tree", "-b --max-depth=0 tree", "-sb --exclude='*.log' tree",
        "-b -c tree/a2 tree/a10", "-s -B1 tree", "-0 -b tree/a2", "-sh tree/a2",
        "-x -s tree", files=files)
    add("du", "-bls tree", files=files, hardlinks=(("tree/hard", "tree/a2"),))
    add("basename", "-a a/file b/test", "-s .c a/f.c b/g.c", "--zero a/file")
    add("dirname", "-z a/f b/g", "--zero a/b")
    add("mkfifo", "--mode=640 pipe", "-m u=rw,g=r pipe")

    # Pipelines use deliberately nontrivial ordering, separators and records.
    lines = b"beta 10\nalpha 2\nalpha 1\nalpha 1\n"
    add("sort", "-V", "--version-sort", "--sort=version", stdin=b"v10\nv2\nv1\n")
    add("sort", "-h", "--human-numeric-sort", "--sort=human-numeric", stdin=b"20K\n1M\n400\n")
    add("sort", "-g", "--general-numeric-sort", stdin=b"2e3\n5.5\n11\n")
    add("sort", "-k2,2n", "-k2nr", "-s -k1,1", "-k1,1 -k2,2n", "--parallel=2", "-S 1M",
        "--buffer-size=1M", "-T .", "--output=result", "-u -k1,1", "--sort=numeric", stdin=lines)
    add("sort", "--files0-from=names", files=(("a", lines), ("names", b"a\0")))
    add("sort", "-m a b", "--merge a b", files=(("a", b"a\nz\n"), ("b", b"m\n")))
    add("uniq", "-D", "--all-repeated=separate", "--group", "--group=prepend", "-f1",
        "-w5", "-s2", "--check-chars=5", "-c", stdin=lines)
    add("cut", "-b1-2,3-4 --output-delimiter=:", "-b2-3 --complement", "-c1,3",
        "-d, -f1,3 --output-delimiter='|'", "-d, -f1,3 --complement", "-d, -f2 -s",
        "--fields=2 --delimiter=,", "-n -b1-2", stdin=b"aa,bb,cc\nno-delim\n")
    add("cut", "-z -d: -f2", stdin=b"one:1\0two:2\0")
    add("paste", "-d, - -", "-s -d:", "--serial --delimiters=,", stdin=lines)
    add("paste", "-z -d, - -", stdin=b"a\0b\0c\0d\0")
    ordered = (("a", b"a 1\nb 2\n"), ("b", b"b 3\nc 4\n"))
    add("join", "-a1 a b", "-v2 a b", "-a1 -a2 -e X -o auto a b", "--header a b",
        "--nocheck-order a b", "-o 1.2,2.2 a b", files=ordered)
    add("comm", "--total a b", "--output-delimiter=: a b", "--check-order a b",
        "-12 a b", files=(("a", b"a\nb\n"), ("b", b"b\nc\n")))
    add("tr", "-s '[:space:]' ' '", "-t abc xy", "--truncate-set1 abc xy",
        "-cd '[:digit:]'", "-ds 0 x", stdin=b"abc  001xxx\n")
    add("tac", "-b -s ,", "-r -s '[,:]'", "--separator=,", stdin=b"a,b:c,")
    add("head", "-n -2", "-c -3", "-v -n1", "--lines=+2", stdin=lines)
    add("tail", "-n +2", "-c +3", "-v -n1", "--lines=2", stdin=lines)
    for util in ("head", "tail"):
        add(util, "-z -n2", "-zv -n1", "--zero-terminated -n1", stdin=b"a\0b\0c\0")
    add("wc", "-L", "--max-line-length", "--chars", "--words", stdin=b"123\tZ\n12\n")
    add("wc", "--files0-from=names", "--total=only a b", "--total=never a b",
        files=ordered + (("names", b"a\0b\0"),))
    add("cat", "-u", "-A", "--show-tabs", "--squeeze-blank", stdin=b"x\tb\n\n\n\r\n")
    add("split", "-d -l 2", "-l2 --numeric-suffixes=7", "-l2 --additional-suffix=.txt",
        "-n 2", "-n l/2", "-n r/2", "-C 10", "-t : -l1", "-x -l1", stdin=lines)
    add("csplit", "-s -f part -b '%03d' - 2", "-s -z - 1", "-s --suppress-matched - 2", stdin=lines)
    add("fold", "-sw 8", "-b -w 6", "--spaces --width=8", stdin=b"some text here\n")
    add("fmt", "-s -w 12", "-u -w 12", "-c -w 12", "-t -w 12",
        "-p '> ' -w 12", stdin=b"> alpha beta gamma\n> delta    epsilon\n")
    for util in ("expand", "unexpand"):
        add(util, "-t 2,6", "--tabs=4", "-t 2,4,+4", stdin=b"    1\t2\t3\t4\n")
    add("nl", "-ba -w2", "-v 4 -i 3", "-n rz -w4", "-s: -ba", "-bpalpha", stdin=lines)
    add("pr", "-T -2 -a -w40", "-T -n", "-T -d", "-T -o 4", "-T -s, -2", stdin=lines)
    add("numfmt", "--to=iec", "--to=si", "--to=iec-i --suffix=B",
        "--format='%8f'", "--to=si --round=down", stdin=b"1500\n2048\n")
    add("seq", "-w 9 11", "-s, 1 3", "-f '%03g' 1 3", "-f '%.2f' 0 .5 1")
    add("date", "-u -d @0 +%F", "-u -d @0 --iso-8601=seconds", "-u -d @0 -R",
        "-u -d @0 --rfc-3339=seconds", "-u -d '2020-01-01 +1 day' +%F", "-u -r src +%s",
        "-u -f dates +%F", files=(("src", b""), ("dates", b"@0\n@86400\n")), mtimes_ns=times[:1])
    add("od", "-An -tx1", "--endian=big -An -tu2", "-w4 -Ax -tc", "-j1 -N3 -An -tu1",
        stdin=b"abcdefg\n")
    add("cksum", "-a sha256", "--algorithm=crc32b", "--untagged -a sha1", "--raw -a sha256", stdin=lines)
    for util in ("sha256sum", "md5sum", "sha512sum", "b2sum"):
        add(util, "--tag src", "--zero src", "--binary src", files=pair)
    add("b2sum", "-l 128", "--length=256", stdin=b"abc")
    add("basenc", "--base64url", "--base32hex", "--base2msbf", "--base2lsbf",
        "--base16", "--z85", stdin=b"\xfb\xff\x01a")
    for util in ("base32", "base64"):
        add(util, "-w 2", "--wrap=0", stdin=lines)
    add("printf", "'%q\\n' 'a b'", "'%b' 'a\\x41'", "'%08x' 17", "'%.3f' 1.25")
    add("env", "-i -0 A=a B=b", "--ignore-environment A=b", "-i -S '/usr/bin/printf %s hello'",
        "-i --chdir=dir /bin/sh -c 'pwd'", dirs=("dir",))
    add("printenv", "-0 LC_ALL TZ", "--null TZ")
    add("tee", "-a dst", "--output-error=exit dst", "-p dst", "-i dst", files=pair, stdin=lines)

    # GNU grep, findutils, sed and diffutils.
    text = b"one\nmatch\nthree\nfour\nfive\nmatch\nseven\n"
    add("grep", "-A1 match", "-B 1 match", "-C1 match", "--context=1 match",
        "-nC1 --group-separator=SEP match", "-C1 --no-group-separator match",
        "-H --label=pipe match", "--line-buffered match", "--color=never match",
        "--color=always match", "-Tn match", "-o -b match", "--max-count=1 match", stdin=text)
    add("grep", "-I match", stdin=b"match\0line\n", status=1)
    add("grep", "-a match", "--binary-files=text match", stdin=b"match\0line\n")
    add("grep", "-rh --include='*.log' data tree", "-rh --exclude-from=ignore data tree",
        "-h -d skip data tree tree/sub/z.log", files=files + (("ignore", b"*.tmp\n"),))
    add("sed", "-n '2,4p'", "-n '0,/match/p'", "-n '1~2p'", "-n '2,+2p'",
        "-n '2q; p'", "-n '2Q; p'", "'s/match/YES/2'", "'s/match/\\U&/g'",
        "'y/oe/OE/'", "'N;s/\\n/:/'", "'1h;2G'", "'/match/b;d'",
        "-u 's/one/two/'", "--sandbox 's/one/two/'", "--posix 's/one/two/'", stdin=text)
    add("sed", "-z 's/^/x/'", "--null-data 's/^/x/'", stdin=b"a\0b\0")
    add("sed", "-s -n '1p' a b", "-f script a", "-i.bak 's/1/2/' a",
        files=ordered + (("script", b"s/a/A/\n"),))
    add("find", "tree -name a2 -printf '%P:%s\\n'", "tree -name a2 -printf '%h/%f\\n'",
        "tree -name a2 -print0", "tree -name a2 -fprint list", "tree -name a2 -fprint0 list",
        "tree -name a2 -fprintf list '%P\\n'", "tree -iname A2", "tree -ipath '*/A2'",
        "tree -maxdepth 1 -name a2", "tree -mindepth 2 -type f", "tree -name sub -prune",
        "tree -type f -empty", "tree -size 5c", "tree -name a2 -perm /400", "tree -name a2 -readable",
        "tree -name a2 -exec printf '%s\\n' {} +", "tree -name a2 -execdir printf '%s\\n' {} ';'",
        "tree -name a2 -delete", "tree -name a2 -quit", "tree -name a2 -newermt 2000-01-01",
        "tree -name a2 -samefile tree/a2", "-O2 tree -name a2", "-files0-from roots -name a2",
        "tree -regextype posix-extended -regex '.*/a[0-9]'", files=files + (("roots", b"tree\0"),))
    add("xargs", "-n2 printf '<%s>'", "-L1 printf '<%s>'", "-P2 -n4 printf '<%s>'",
        "-I{} printf '<%s>' '{}'", "-E STOP printf '<%s>'", "-s 40 printf '<%s>'",
        "-t printf '<%s>'", stdin=b"a b\nSTOP\nc\n")
    add("xargs", "-d, printf '<%s>'", "--delimiter=, printf '<%s>'", stdin=b"a b,c")
    add("xargs", "-a args printf '<%s>'", files=(("args", b"a b\n"),))
    add("xargs", "-r printf x", "--no-run-if-empty printf x")
    changed = (("a", b"foo\nbar\n"), ("b", b"foo\nbaz\n"))
    add("diff", "-u -L a -L b a b", "-U0 -L a -L b a b", "-c -L a -L b a b",
        "-q a b", "-y -W40 a b", "--color=never a b", "-e a b", "-n a b",
        "--unchanged-line-format='' --old-line-format='-%L' --new-line-format='+%L' a b",
        files=changed, status=1)
    add("diff", "-u a b", "-U0 a b", "-c a b", "-y a b", "-L left -L right a b",
        files=changed, mtimes_ns=(("a", 1000000000000000000), ("b", 1000000000000000000)), status=1)
    add("diff", "-i a b", files=(("a", b"BAR\n"), ("b", b"bar\n")))
    add("diff", "-I 'ba.' a b", files=changed)
    add("diff", "-w a b", "-b a b", "-Z a b", files=(("a", b"a \n"), ("b", b"a\n")))
    add("diff", "-B a b", files=(("a", b"a\n\n"), ("b", b"a\n")))
    add("diff", "-r -x '*.log' d1 d2", files=(("d1/a.log", b"1"), ("d2/a.log", b"2")))
    add("cmp", "-n 3 a b", "--bytes=3 a b", files=changed)
    add("cmp", "-l a b", "-b a b", "-s a b", files=changed, status=1)
    add("sdiff", "-s a b", "-w 40 a b", "-l a b", files=changed, status=1)
    add("diff3", "-m a b c", "-e a b c", "-x a b c", files=changed + (("c", b"foo\nbaz\n"),))

    # Compare extracted trees rather than incidental archive metadata.
    stream = BytesIO()
    with tarfile.open(fileobj=stream, mode="w", format=tarfile.USTAR_FORMAT) as archive:
        for name, data in (("pkg/item", b"abc\n"), ("pkg/skip.log", b"skip\n")):
            info = tarfile.TarInfo(name)
            info.size = len(data)
            archive.addfile(info, BytesIO(data))
    tar = (("a.tar", stream.getvalue()),)
    add("tar", "-xf a.tar --strip-components=1", "-xf a.tar --exclude='*.log'",
        "-xf a.tar --no-same-owner", "-xf a.tar --no-same-permissions",
        "-xf a.tar --delay-directory-restore", "-xf a.tar --touch", "-tf a.tar --wildcards '*.log'",
        "-tf a.tar --exclude-from=ignore", "-tf a.tar -T members", "-xf a.tar --one-top-level=out",
        "-xOf a.tar pkg/item", "-xf a.tar --transform='s/^pkg/root/'", provider="tar",
        files=tar + (("ignore", b"*.log\n"), ("members", b"pkg/item\n")))
    add("tar", "--skip-old-files -xf a.tar", "--overwrite -xf a.tar", provider="tar",
        files=tar + (("pkg/item", b"keep"),))

    # Only deterministic, unprivileged operations on synthetic input.
    add("cal", "-m 2 2024", "-j 2 2024", "-3 2 2024", "-y 2024", "--week 2 2024",
        "--iso 2 2024", provider="util-linux")
    add("hexdump", "-s 1 -n 2 -C input", provider="util-linux", files=(("input", b"abc123\n"),))
    add("hexdump", "-C", "-b", "-d", "-v -x",
        "-e '1/1 \"%02x\"'", stdin=b"abc123\n", provider="util-linux")
    add("rev", "-0", "--zero", stdin=b"ab\0cd\0", provider="util-linux")
    add("getfacl", "-cp src", "-cn src", "--omit-header src", "-c --access src",
        "-c -d src", provider="acl", files=pair, modes=(("src", 0o640),))
    add("setfacl", "-m u:12345:r-- src", "--test -m u:12345:r-- src", "-b src",
        "-n -m u:12345:rw-,m::rw- src", provider="acl", files=pair)
    add("setfacl", "-m d:u::rwx sub", "-k sub", provider="acl", dirs=("sub",))
    add("ps", "-p 1 -o pid=", "--no-headers -p 1 -o pid", "--pid 1 -o pid=",
        "-p 1 -o pid=ID", provider="procps")
    add("pgrep", "-F pidfile -f .", "--pidfile=pidfile -f .", provider="procps",
        files=(("pidfile", b"1\n"),))
    add("sysctl", "-n kernel.ostype", "-N kernel.ostype", "-e missing.option",
        "--values kernel.ostype", provider="procps")
    add("awk", "-F: '{print $2}'", "-v v=ok 'BEGIN {print v}'", "'{s += $2} END {print s}'",
        "'NR==2 {print $1}'", "'/abc/ {print toupper($1)}'", "'{printf \"%03d\\n\", NR}'",
        "-f prog", provider="busybox", stdin=b"abc:3 1\ndef:4 2\n",
        files=(("prog", b"{print $1}\n"),))
    add("bc", "-q", "-l", provider="busybox", stdin=b"3/2\n")
    add("strings", "-n 3", "-t x", "-o", provider="busybox", stdin=b"\0abc\0abcdef\0")
    add("xxd", "-l 2 -s 1 input", provider="busybox", files=(("input", b"abcdef"),))
    add("xxd", "-p", "-g 1", "-c 4", "-i", provider="busybox", stdin=b"abcdef")
    add("tree", "-a tree", "-L 1 tree", "-d tree", "-i tree", provider="busybox", files=files)
    add("ipcalc", "-n 192.0.2.1/24", "-b 192.0.2.1/24", "-m 192.0.2.1/24",
        "-p 192.0.2.1/24", provider="busybox")
    add("getopt", "-o ab: -- -a -b val", "-o a -l all -- --all", "-u -o a -- -a",
        provider="busybox")
    add("uuencode", "-m example", provider="busybox", stdin=b"abc")
    # Include metadata-sensitive and file-writing cases in addition to streams.
    add("cp", "-f src dst", "--force src dst", files=pair, modes=(("dst", 0o444),))
    add("cp", "--update=older src dst", "-a --no-preserve=ownership src dst",
        "--preserve=timestamps src dst", files=pair, mtimes_ns=times, check_mtimes=("dst",))
    add("cp", "--preserve=links src other out", "-a src other out",
        files=pair, hardlinks=(("other", "src"),), dirs=("out",))
    add("mv", "-u src dst", files=pair, mtimes_ns=(("src", 1700000000000000002),
        ("dst", 1700000000000000001)), check_mtimes=("dst",))
    for util in ("ls", "dir", "vdir"):
        add(util, "-l src", "-1F src", "-1F link", "-1L link", "-1 --color=never src",
            files=pair, modes=(("src", 0o755),), links=(("link", "src"),), mtimes_ns=times)
    add("ls", "-1F bin", "-1 --indicator-style=classify bin",
        files=(("bin/tool", b"abc"),), modes=(("bin/tool", 0o755),))
    add("du", "-b tree", "-sb tree", "--apparent-size tree", "-s tree",
        files=(("tree/sub/file", b"abc"),), hardlinks=(("tree/alias", "tree/sub/file"),))
    add("du", "-b root", "-sb root", files=(("root/a", b"a"),))
    add("touch", "-h -d @946684800 link", files=pair, links=(("link", "src"),),
        mtimes_ns=times, check_mtimes=("src",))
    add("truncate", "--size=2 dst", "-s2 dst", "-s 1K dst", "-s 2 -- dst", files=pair)
    add("dd", "if=src of=dst conv=notrunc status=none", "if=src of=dst seek=1 bs=1 status=none",
        "if=src of=dst conv=sync bs=8 status=none", "if=src of=dst bs=1K status=none",
        "if=src of=dst ibs=1 obs=2 status=none", "if=src of=dst iflag=fullblock status=none",
        files=(("src", b"abc"), ("dst", b"123456")))
    add("env", "-i -u HOME A=a", "-i -v A=b")
    add("pathchk", "-p a/b", "-P ./a", "--portability a/b")
    add("factor", "-h 12", "--exponents 12")
    add("shuf", "-n 0", "-e only", "--head-count=1 -e only")
    add("test", "a = a", "src -ef alias", "-O src", "-G src",
        files=pair, hardlinks=(("alias", "src"),))
    add("expr", "length abcd", "substr abcd 2 2", "index abcd d", "match abc 'a.*'")
    add("printf", "'%q' 'some text'", "'%b' '\\0101'", "'%d' 0x2a")
    add("pwd", "-L", "--physical", pwd_suffix=".")
    add("numfmt", "--from=iec", "--from=auto --to=si", stdin=b"1K\n")
    add("cut", "-d: -f2,3 --output-delimiter=,", "-b1,3 --output-delimiter=,",
        "-c1-2,3-4 --output-delimiter=,", stdin=b"a:b:c\n")
    add("sort", "-k2,2V", "-k2,2h", "-k2,2g", stdin=b"a 9\nb 10\n")
    add("uniq", "-z -c", "--zero-terminated --group", stdin=b"a\0a\0b\0")
    add("grep", "--after-context=1 match", "--before-context=1 match", "-1 match",
        "-n -o match", "--line-regexp match", "-F -e match -e seven", stdin=text)
    add("sed", "-n '2,3!p'", "-n '$='", "'s/match/x/I'", "'/match/,+1d'", "'2i text'",
        "-n 's/match/ok/p'", "'s/match/ok/;t;d'", stdin=text)
    add("find", "tree -name a2 -printf '%f\\0'", "tree -name a2 -print -quit",
        "tree -name a2 -execdir printf '%s\\n' {} +", "tree -xtype f -name a2",
        "tree -depth -name sub -print", "tree -name a2 -printf '%m %s %p\\n'", files=files)
    add("xargs", "--max-lines=1 printf '<%s>'", "--eof=STOP printf '<%s>'",
        "--arg-file=args printf '<%s>'", "--max-chars=50 printf '<%s>'",
        stdin=b"a\nSTOP\nb\n", files=(("args", b"x\n"),))
    add("tar", "-xf a.tar --strip=1", "-xf a.tar --no-overwrite-dir",
        "-xf a.tar --keep-old-files", "-xf a.tar -p",
        "-xf a.tar --no-recursion", "-xf a.tar --no-anchored --exclude=skip.log",
        "-xf a.tar --wildcards 'pkg/*'", "-xf a.tar --show-transformed-names", files=tar, provider="tar")
    for util in ("gzip", "bzip2"):
        add(util, "-k src", "src", provider="busybox", files=(("src", b"content"),))
    add("unzip", "-l z.zip", "-p z.zip item", "-t z.zip", "-q z.zip", provider="busybox",
        files=(("z.zip", zip_fixture()),))
    add("patch", "-p1", "-p1 --dry-run", "-p1 -N", "-p1 -s", "-p1 -f",
        provider="busybox", files=(("src", b"old\n"),),
        stdin=b"--- a/src\n+++ b/src\n@@ -1 +1 @@\n-old\n+new\n")
    add("getfattr", "-d src", provider="busybox", files=pair)
    add("awk", "'BEGIN {print 1+2}'", "'BEGIN {print length(\"abc\")}'",
        "'{print $1, $2}'", "'NR>1 {print $1}'", "'{gsub(/a/,\"A\"); print}'",
        provider="busybox", stdin=b"abc 2\ndef 3\n")
    return rows


def probe(case, accepted):
    row = {"provider": case.family, "util": case.util, "args": case.name}
    try:
        upstream = reference_command(case.family, case.util)
    except RuntimeError as error:
        return dict(row, category="unavailable", reason=str(error))
    local = command(DEFAULT_BIN.resolve(), case.util)
    expected = execute(upstream, case, timeout=4)
    if expected[0] != accepted:
        return dict(row, category="reference status", reason=repr(expected[:3])[:220])
    actual = execute(local, case, timeout=4)
    if expected == actual:
        return dict(row, category="match")
    if execute(upstream, case, timeout=4) != expected or execute(local, case, timeout=4) != actual:
        return dict(row, category="unstable")
    labels = ("status", "stdout", "stderr", "tree")
    fields = [key for key, left, right in zip(labels, expected, actual) if left != right]
    if actual[0] < 0:
        category = "signal"
    elif actual[0] != accepted:
        category = "different status"
    elif "tree" in fields:
        category = "same status, different files"
    elif "stdout" in fields:
        category = "same status, different output"
    else:
        category = "diagnostic only"
    row.update(category=category, fields=fields, detail=describe_difference(expected, actual),
               upstream=repr(expected[:3])[:280], lutils=repr(actual[:3])[:280])
    if "tree" in fields:
        for key, result in (("reference_files", expected), ("actual_files", actual)):
            row[key] = [[f[0], f[1], oct(f[2]), repr(f[5])[:96], f[7], f[8:]] for f in result[3]]
    if case.family == "gnu" and case.util not in REFERENCE_ENV:
        try:
            other = execute(reference_command("uutils", case.util), case, timeout=4)
        except RuntimeError:
            row["uutils"] = "unavailable"
        else:
            row["uutils"] = ("agrees with GNU" if other == expected else
                             "agrees with lutils" if other == actual else "other")
    return row


def main():
    known_argv = {(c.util, c.args) for c in cases(Path(os.environ["LUTILS_TEST_SOURCES"]))}
    commands = implemented_utilities()
    results = []
    for case, accepted in examples():
        assert case.util in commands, case.util
        try:
            row = probe(case, accepted)
        except ExecutionTimeout as error:
            row = dict(provider=case.family, util=case.util, args=case.name,
                       category="timeout", reason=str(error))
        row["argv_in_corpus"] = (case.util, case.args) in known_argv
        results.append(row)
        if row["category"] != "match":
            print(json.dumps(row, ensure_ascii=True))
    for row in metadata_cases():
        row["argv_in_corpus"] = ("cp", tuple(shlex.split(row["args"]))) in known_argv
        results.append(row)
        print(json.dumps(row, ensure_ascii=True))
    print(f"Checked {len(results)} examples for {len({r['util'] for r in results})} utilities")
    print(Counter(row["category"] for row in results))
    Path("option-audit.json").write_text(json.dumps(results, indent=2) + "\n")


if __name__ == "__main__":
    main()
