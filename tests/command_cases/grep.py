"""GNU grep streaming, recursive traversal and NUL-delimited names."""

from corpus import Case


CASES = [
    Case("gnu", "grep", "fixed-chunk-crossing", ("-F", "xyz", "input"),
         files=(("input", b"a" * (4 * 1024 * 1024 - 2) + b"xyz\n"),)),
    Case("gnu", "grep", "recursive-null-filenames",
         ("-rlZ", "/etc/xdg/herbstluftwm", "share/", "doc/", "scripts/"),
         files=(("share/name with\nnewline", b"/etc/xdg/herbstluftwm\n"),
                ("doc/example", b"none\n"), ("scripts/sub/app", b"/etc/xdg/herbstluftwm\n"))),
    Case("gnu", "grep", "recursive-current", ("-rl", "needle", "-Z"),
         files=(("sub/path", b"needle"), ("other", b"no"))),
    Case("gnu", "grep", "recursive-explicit-dot", ("--recursive", "-n", "needle", "."),
         files=(("sub/file", b"no\nneedle\n"),)),
    Case("gnu", "grep", "recursive-include", ("-rl", "--include", "Cargo.toml", "0\\.0\\.0", "."),
         files=(("crate/Cargo.toml", b"0.0.0"), ("crate/lock", b"0.0.0"))),
    Case("gnu", "grep", "recursive-repeated-include",
         ("-Rl", "--include=*.desktop", "--include=*.service",
          "share/applications", "share/dbus-1/services", "-e", "fcitx5"),
         files=(("share/applications/app.desktop", b"fcitx5"),
                ("share/applications/app.cfg", b"fcitx5"),
                ("share/dbus-1/services/app.service", b"fcitx5"))),
    Case("gnu", "grep", "recursive-exclude-dir",
         ("-rl", "--exclude-dir=vendor", "--include=*.[ch]", "--exclude=test.*", "x", "src"),
         files=(("src/main.c", b"x"), ("src/vendor/file.h", b"x"),
                ("src/test.c", b"x"), ("src/other", b"x"))),
    Case("gnu", "grep", "recursive-physical", ("-rl", "needle", "alias"),
         files=(("example/file", b"needle"), ("other", b"needle")),
         links=(("alias", "example"), ("example/link", "../other"))),
    Case("gnu", "grep", "recursive-logical", ("-Rl", "needle", "links"),
         files=(("example/file", b"needle"),), links=(("links/alias", "../example"),)),
    Case("gnu", "grep", "null-filename-prefix", ("-HZn", "needle", "input"),
         files=(("input", b"no\nneedle\n"),)),
    Case("gnu", "grep", "null-name-and-record", ("-Hz", "--null", "hit", "input"),
         files=(("input", b"hit\nhit\0other\0"),)),
]
