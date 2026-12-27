# SPDX-License-Identifier: Apache-2.0
"""Small stdin probes for option interactions outside the mutation seed corpus."""

from corpus import Case


def stream_probes() -> list[Case]:
    probes = []

    def add(util: str, name: str, data: bytes, *args: str) -> None:
        probes.append(Case("gnu", util, f"{util}-{name}", args=args, stdin=data))

    # Put the inactive separator inside a record, including when sorting or
    # grouping by just part of the record. Leave the final record unterminated.
    for kind, sep, embedded, flags in (("lf", b"\n", b"\0", ()), ("nul", b"\0", b"\n", ("-z",))):
        rows = sep.join((b"a" + embedded + b"x", b"", b"\xff", b"end"))
        for util in ("head", "tail"):
            for ending, data in (("partial", rows), ("terminated", rows + sep)):
                for sign, count in (("minus", "-2"), ("plus", "+2")):
                    add(util, f"{kind}-{ending}-{sign}", data, *flags, "-n", count)

        keys = sep.join((b"z:2", b"b:10", b"a:02", b"c:-1" + embedded + b"x"))
        add("sort", f"{kind}-stable-field", keys, *flags, "-s", "-t:", "-k2,2n")
        add("sort", f"{kind}-unique-field", keys, *flags, "-u", "-t:", "-k2,2n")
        words = sep.join((b" b!", b"B", b"\ta", b"a" + embedded, b"a.", b""))
        add("sort", f"{kind}-dictionary-fold", words, *flags, "-bdfu")
        add("sort", f"{kind}-printable-reverse", words, *flags, "-ifrs")

        groups = sep.join((b"", b"", b"solo", b"A1", b"a2", b"x" + embedded, b"B", b"b"))
        for mode in ("prepend", "append", "both"):
            add("uniq", f"{kind}-group-{mode}", groups, *flags, "-i", "-w1", f"--group={mode}")
        for mode in ("prepend", "separate"):
            add("uniq", f"{kind}-repeated-{mode}", groups, *flags, "-i", "-w1",
                f"--all-repeated={mode}")
        add("uniq", f"{kind}-count-repeated", groups, *flags, "-icd", "-w1")
        add("uniq", f"{kind}-count-unique", groups, *flags, "-icu", "-w1")

        fields = sep.join((b":a::c:", b"plain", b"", b"x:" + embedded + b":y", b":"))
        add("cut", f"{kind}-empty-fields", fields, *flags, "-s", "-d:", "-f1,3-",
            "--output-delimiter=::")
        add("cut", f"{kind}-complement-fields", fields, *flags, "-d:", "-f2,4",
            "--complement", "--output-delimiter=")
        add("cut", f"{kind}-overlap", fields, *flags, "-b1-2,2-3,5-", "--output-delimiter=|")
        add("cut", f"{kind}-complement-bytes", fields, *flags, "-b2,4", "--complement",
            "--output-delimiter=|")

    binary = b"a\xff\n\0b\x80\nend"
    for util in ("head", "tail"):
        add(util, "bytes-minus-zero", binary, "--bytes=-0")
        add(util, "lines-then-bytes", binary, "-n1", "-c2")
        add(util, "verbose-nul", binary, "-q", "-v", "-zn1", "-")

    numbers = b"-0\n0.00\n.5x\n0.500y\n2\n10"
    add("sort", "numeric-check-equal", numbers, "-nCu")
    add("sort", "numeric-reverse-ties", numbers, "-nru")
    add("sort", "version-reverse", b"v1.10\nv1.9\nv1.09\nv1.2", "-Vr")
    add("sort", "human-unique", b"1M\n12K\n2\n01M\n-3K", "-hu")

    add("uniq", "skip-then-limit", b" x\tAB1\ny ab2\nz AB3\nx B", "-ic", "-f1", "-s1", "-w2")
    add("uniq", "multibyte-skip", "éa\nêa\nøb".encode(), "-c", "-s1")
    add("cut", "nul-field-delimiter", b"a\0b\0c\nplain\n\0x", "-d", "", "-s", "-f2")
    add("cut", "adjacent-byte-ranges", b"abcde\nfgh", "-b1-2,3-4", "--output-delimiter=,")
    for unit in ("-b", "-c"):
        add("cut", f"multibyte{unit}", "é中ab\n".encode() + b"a\xffbc", unit, "2,4-")

    for kind, data in (("controls", b"a\tb\bc\rd\fe\v\0\tz"),
                       ("invalid", b"\xff \x80a\n\xe2\x82"),
                       ("wide", "a\u00a0b\u2060中\te\u0301".encode())):
        add("wc", f"{kind}-columns", data, "-Lcmwl")
        add("wc", f"{kind}-max-only", data, "-L")
        add("wc", f"{kind}-repeated-stdin", data, "-wm", "--total=only", "-", "-")

    for kind, data in (("blank", b"\n\n\n\t\n\n\n \n\n\nend"),
                       ("crlf", b"\r\n\n\n\r\r\n\t\x7f\xff\0\r")):
        add("cat", f"{kind}-number-squeeze", data, "-nsET")
        add("cat", f"{kind}-nonblank-first", data, "-bnsA")
        add("cat", f"{kind}-nonblank-last", data, "-nsAb")

    runs = b"\0\0aa11aa\t \n\n--bb\xff\xff\x80"
    add("tr", "delete-then-squeeze", runs, "-ds", "[:digit:]", "[:alpha:]")
    add("tr", "complement-squeeze", runs, "-cs", "[:alpha:]", r"\n")
    add("tr", "control-range", runs, "-s", r"\000-\037", " ")
    add("tr", "high-octal", runs, r"\200\377", r"\377\000")
    add("tr", "squeeze-only", runs, "-s", r"\000[:punct:]\377")
    add("tr", "truncate-squeeze", runs, "-ts", "a-z", "X")
    add("tr", "duplicate-source", runs, "aba", "XYZ")
    add("tr", "repeat-in-middle", b"abcdefg", "a-g", "A[x*]Z")

    for kind, data in (("columns", b"ab\tcd\bef\rghi\nabc def ghi"),
                       ("wide", "é中 e\u0301ab\n中中 x".encode())):
        add("fold", f"{kind}-display", data, "-w", "4")
        add("fold", f"{kind}-bytes", data, "-b", "-w", "4")
        add("fold", f"{kind}-spaces", data, "-s", "-w", "4")

    for kind, data in (("indent", b"  one two\n  three four\n\n five six"),
                       ("spacing", b"Yes.  No!\nMaybe?   Last line.")):
        add("fmt", f"{kind}-wrap", data, "-w", "14")
        add("fmt", f"{kind}-uniform", data, "-u", "-w", "14")
        add("fmt", f"{kind}-split-only", data, "-s", "-w", "14")

    for kind, data in (("mixed", b"  \t  a   \tb\b\t   \n\t   "),
                       ("wide", "    中  \te\u0301   \t".encode())):
        add("expand", f"{kind}-initial", data, "-i", "-t2,5")
        add("expand", f"{kind}-repeat", data, "-t2,5,+3")
        add("unexpand", f"{kind}-initial", data, "-a", "--first-only", "-t2,5")
        add("unexpand", f"{kind}-repeat", data, "-t2,5,+3")

    return probes
