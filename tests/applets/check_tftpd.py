# SPDX-License-Identifier: Apache-2.0
"""Independent TFTP peer, descriptor confinement tests and real client transfers."""

from contextlib import contextmanager
import os
from pathlib import Path
import selectors
import socket
import struct
import subprocess
import sys
import tempfile

DAEMON = [sys.argv[1], "tftpd"]
CLIENT = [sys.argv[1], "tftp"]


def packet(opcode, number, data=b""):
    return struct.pack("!HH", opcode, number) + data


def request(name, *, write=False, mode="octet", options=b""):
    return bytes([0, 2 if write else 1]) + f"{name}\0{mode}\0".encode() + options


@contextmanager
def serve(root, first, *flags, error=False):
    with socket.socket(type=socket.SOCK_DGRAM) as listener, socket.socket(type=socket.SOCK_DGRAM) as peer:
        listener.bind(("127.0.0.1", 0))
        peer.bind(("127.0.0.1", 0))
        peer.settimeout(4)
        child = subprocess.Popen([*DAEMON, *flags, root], stdin=listener, stdout=subprocess.PIPE,
                                 stderr=subprocess.PIPE)
        try:
            peer.sendto(first, listener.getsockname())
            reply, addr = peer.recvfrom(65536)
            assert addr[0] == "127.0.0.1" and addr != listener.getsockname()
            peer.connect(addr)
            yield reply, peer, addr
            out, err = child.communicate(timeout=5)
            assert child.returncode == int(error) and not out and bool(err) == error, (out, err)
        finally:
            if child.poll() is None:
                child.kill()
            child.wait()


def reject(root, req, code, *flags):
    with serve(root, req, *flags, error=True) as (reply, _, _):
        assert reply.startswith(packet(5, code)) and reply.endswith(b"\0"), (req, reply)


def confinement(root, outside):
    outside.write_bytes(b"outside")
    (root / "link").symlink_to(outside)
    (root / "escape").symlink_to(root.parent)
    os.link(outside, root / "hard")
    os.mkfifo(root / "fifo")
    for name in ["../outside", str(outside), "sub/../image", ".hidden", "sub//image",
                 "a\\b", "link", "hard", "escape/outside", "fifo", "sub"]:
        reject(root, request(name), 2)
    for name in ["link", "escape/fresh", "../fresh", "sub/.hidden", "/abs", "x/../y"]:
        reject(root, request(name, write=True), 2, "-c")
    reject(root, request("new", write=True), 2)
    reject(root, request("image", write=True), 6, "-c")
    reject(root, request("unknown"), 1)
    assert outside.read_bytes() == b"outside" and not (root.parent / "fresh").exists()


def malformed(root):
    for req in (b"\0", b"\0\1no-end", b"\0\1\0octet\0", request("image", mode="mail"),
                request("x" * 504), b"\0\4\0\0", b"\0\7"):
        reject(root, req, 4)
    for options in (b"blksize\x007\0", b"timeout\x00256\0", b"tsize\x001\0",
                    b"blksize\x008\0BLKSIZE\x008\0", b"x\0", b"windowsize\x000\0"):
        reject(root, request("image", options=options), 8)
    reject(root, request("new", write=True, options=b"tsize\x0067108865\0"), 3, "-c")


def download(root):
    opts = b"blksize\x008\0tsize\x000\0windowsize\x004\0vendor\0x\0"
    with serve(root, request("image", options=opts)) as (reply, peer, addr):
        assert reply == b"\0\6blksize\x008\0tsize\x0016\0windowsize\x001\0", reply
        peer.send(packet(4, 0))
        first = packet(3, 1, b"01234567")
        assert peer.recv(1024) == first
        with socket.socket(type=socket.SOCK_DGRAM) as stray:
            stray.settimeout(3)
            stray.sendto(packet(4, 1), addr)
            assert stray.recv(1024).startswith(packet(5, 5))
        assert peer.recv(1024) == first  # lost ACK
        peer.send(packet(4, 1))
        assert peer.recv(1024) == packet(3, 2, b"89abcdef")
        peer.send(packet(4, 2))
        assert peer.recv(1024) == packet(3, 3)
        peer.send(packet(4, 3))
    with serve(root, request("image", options=b"unknown\0x\0")) as (reply, peer, _):
        assert reply == packet(3, 1, b"0123456789abcdef")
        peer.send(packet(4, 1))


def upload(root):
    target = root / "sub" / "new"
    opts = b"blksize\x008\0tsize\x0011\0"
    req = request("sub/new", write=True, mode="NeTaScIi", options=opts)
    with serve(root, req, "-c") as (reply, peer, _):
        assert reply == b"\0\6" + opts
        for _ in range(2):
            peer.send(packet(3, 1, b"abcdefg\r"))
            assert peer.recv(1024) == packet(4, 1)
        assert not target.exists()
        for _ in range(2):
            peer.send(packet(3, 2, b"\n\r\0"))
            assert peer.recv(1024) == packet(4, 2)
        assert target.read_bytes() == b"abcdefg\n\r"
    for opts, mode, payload, code in [(b"tsize\x0011\0", "octet", b"short", 3),
                                      (b"", "netascii", b"\r", 4), (b"", "octet", bytes(513), 4)]:
        req = request("bad", write=True, mode=mode, options=opts)
        with serve(root, req, "-c", error=True) as (reply, peer, _):
            assert reply == (b"\0\6" + opts if opts else packet(4, 0))
            peer.send(packet(3, 1, payload))
            assert peer.recv(1024).startswith(packet(5, code))
        assert not (root / "bad").exists()
    with serve(root, request("race", write=True), "-c", error=True) as (reply, peer, _):
        assert reply == packet(4, 0)
        (root / "race").write_bytes(b"winner")
        peer.send(packet(3, 1, b"loser"))
        assert peer.recv(1024).startswith(packet(5, 6))
    assert (root / "race").read_bytes() == b"winner"


def end_to_end(root):
    for mode, payload in [("octet", b""), ("octet", bytes(range(256)) * 17),
                          ("netascii", b"abcdefg\nfoo\rbar\r\n" * 4)]:
        target = root / "transfer"
        for op in ["-p", "-g"]:
            server = subprocess.Popen([*DAEMON, "--listen", "--once", "-p0", "-c", root],
                                      stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            try:
                with selectors.DefaultSelector() as selector:
                    selector.register(server.stderr, selectors.EVENT_READ)
                    assert selector.select(5), "server startup timed out"
                port = server.stderr.readline().split()[-1].decode()
                assert port.isdigit()
                result = subprocess.run([*CLIENT, op, "--tsize", "-b", "64", "-m", mode,
                                         "-l", "-", "-r", "transfer", "127.0.0.1", port],
                                        input=payload if op == "-p" else b"", capture_output=True, timeout=12)
                assert result.returncode == 0 and not result.stderr, result
                assert result.stdout == (b"" if op == "-p" else payload)
                assert server.communicate(timeout=5) == (b"", b"") and server.returncode == 0
                assert target.read_bytes() == payload
            finally:
                if server.poll() is None:
                    server.kill()
                server.wait()
        target.unlink()


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp, "root")
    root.mkdir()
    (root / "sub").mkdir()
    (root / "image").write_bytes(b"0123456789abcdef")
    confinement(root, Path(tmp, "outside"))
    malformed(root)
    download(root)
    upload(root)
    end_to_end(root)
print("TFTP daemon passed independent transfers, confinement, error and end-to-end checks.")
