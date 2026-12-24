"""Compare extended substitutions and capture expansion with GNU sed."""

import subprocess
import sys


def run(command, args, data):
    return subprocess.run(
        [*command, "-E", *args], input=data, capture_output=True, timeout=5
    )


for args, data in [
    ([r"s/([a-z]+):([0-9]+)/\2=\1/g"], b"a:1 b:22\n"),
    ([r"s#(x|xx)([0-9]+)?#[\2:\1:&]#"], b"xx7 x8\nx\nnone"),
    (["-n", r"2,4s/(abc)/\1/gp"], b"abc\nabc abc\nmiss\nabc"),
    (["-e", r"s/^(.)/\1\1/g", "-e", r"s/(.)$/\\\1\&/"], b"abcd\nx\n"),
    ([r"s/(a*)/<\1>/g"], b"\naab\naaa\nbaa\n"),
]:
    expected = run(["sed"], args, data)
    actual = run([sys.argv[1], "sed"], args, data)
    assert expected.returncode == 0 and not expected.stderr, expected
    assert (actual.returncode, actual.stdout, actual.stderr) == (
        0, expected.stdout, b""
    ), (expected, actual)

# Syntax and reference errors must be caught before the first input cycle.
for script in [r"s/(/bad/", r"s/(a)/\2/"]:
    actual = run([sys.argv[1], "sed"], [script], b"")
    assert actual.returncode == 1 and not actual.stdout and actual.stderr, actual
