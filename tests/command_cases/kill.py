"""Signal lookups without sending signals."""

from corpus import Case

CASES = [
    Case("behavior", "kill", name, args, reference="util-linux")
    for name, args in (
        ("number", ("-l", "1")),
        # lutils translates names to numbers (see check_kill_extra.py).
        # This util-linux release prints canonical names for these operands.
        ("name", ("-l", "TERM")),
        ("sig-prefix", ("--list", "SIGINT")),
        ("lowercase", ("-l", "sigpipe")),
        ("exit-status", ("-l", "137")),
        ("last-standard", ("-l", "31")),
        ("alias", ("-l", "IOT")),
    )
]
