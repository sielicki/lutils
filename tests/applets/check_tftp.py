# SPDX-License-Identifier: Apache-2.0
"""Exercise the client against an independent, deliberately lossy loopback peer."""

from contextlib import contextmanager
from pathlib import Path
import random
import socket
import struct
import subprocess
import sys
import tempfile
import time

CLIENT = [sys.argv[1], "tftp"]


def udp():
    sock = socket.socket(type=socket.SOCK_DGRAM)
    sock.bind(("127.0.0.1", 0))
    sock.settimeout(4)
    return sock


def packet(op, seq, body=b""):
    return struct.pack("!HH", op, seq) + body


def ack(seq):
    return packet(4, seq)


def oack(**options):
    return b"\0\6" + b"".join(f"{k}\0{v}\0".encode() for k, v in options.items())


@contextmanager
def transfer(*args, status=0):
    with udp() as server, udp() as peer:
        cmd = [*CLIENT, *args, "127.0.0.1", str(server.getsockname()[1])]
        child = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                 stderr=subprocess.PIPE)
        try:
            request, client = server.recvfrom(65536)
            assert request.endswith(b"\0") and len(request) <= 512
            yield request, server, peer, client, child
            out, err = child.communicate(timeout=6)
            assert child.returncode == status and not out, (cmd, child.returncode, out, err)
            assert bool(err) == bool(status), err
        finally:
            if child.poll() is None:
                child.kill()
            child.wait()


def expect(sock, peer, expected):
    packet_bytes, addr = sock.recvfrom(65536)
    assert (packet_bytes, addr) == (expected, peer), (packet_bytes, addr, expected)


def download(path):
    # Drop the initial request. Negotiate a smaller block and a different TID.
    with transfer("-g", "-b16", "-rfile", "-l", path, "--tsize") as (req, server, peer, client, _):
        assert req == b"\0\1file\0octet\0blksize\x0016\0tsize\x000\0", req
        expect(server, client, req)
        options = oack(BLKSIZE=8, tsize=9)
        peer.sendto(options, client)
        expect(peer, client, ack(0))
        peer.sendto(options, client)
        expect(peer, client, ack(0))
        server.sendto(packet(3, 1, b"invalid"), client)
        assert server.recv(1024).startswith(packet(5, 5))
        first = packet(3, 1, b"01234567")
        for _ in range(2):
            peer.sendto(first, client)
            expect(peer, client, ack(1))
        assert not path.exists()
        peer.sendto(packet(3, 3, b"wrong"), client)
        final = packet(3, 2, b"\xff")
        peer.sendto(final, client)
        expect(peer, client, ack(2))
        assert path.read_bytes() == b"01234567\xff"
        path.write_bytes(b"committed")
        peer.sendto(final, client)
        expect(peer, client, ack(2))
    assert path.read_bytes() == b"committed"


def uploads(path):
    rng = random.Random(1350)
    for width, count in [(8, 0), (8, 7), (8, 8), (8, 9), (8, 256), (512, 512), (65464, 65465)]:
        data = rng.randbytes(count)
        path.write_bytes(data)
        with transfer("-p", "-b", str(width), "-l", path, "-rfile") as (req, _, peer, client, _):
            assert req.startswith(b"\0\2file\0octet\0")
            peer.sendto(oack(blksize=width), client)
            for index in range(count // width + 1):
                n = index + 1
                block = packet(3, n, data[index * width : (index + 1) * width])
                expect(peer, client, block)
                if count == 9 and index == 0:
                    # A stale ACK must neither advance nor trigger immediate retransmission.
                    peer.sendto(ack(0), client)
                    peer.settimeout(0.1)
                    try:
                        raise AssertionError(peer.recv(1024))
                    except TimeoutError:
                        pass
                    peer.settimeout(4)
                    expect(peer, client, block)
                peer.sendto(ack(n), client)


def netascii(path):
    with transfer("-g", "-m", "netascii", "-b8", "-l", path) as (req, _, peer, client, _):
        assert b"\0netascii\0" in req
        peer.sendto(oack(blksize=8), client)
        expect(peer, client, ack(0))
        peer.sendto(packet(3, 1, b"abcdefg\r"), client)
        expect(peer, client, ack(1))
        peer.sendto(packet(3, 2, b"\n\r\0"), client)
        expect(peer, client, ack(2))
    assert path.read_bytes() == b"abcdefg\n\r"
    with transfer("-p", "-m", "ascii", "-l", path) as (_, _, peer, client, _):
        peer.sendto(ack(0), client)
        expect(peer, client, packet(3, 1, b"abcdefg\r\n\r\0"))
        peer.sendto(ack(1), client)


def bounded_retry(path):
    # Keep sending unrelated blocks while the clock runs. Only the original
    # request should be retried and the old destination must survive timeout.
    path.write_bytes(b"original")
    with transfer("-g", "-l", path, status=1) as (req, server, peer, client, proc):
        server.settimeout(0.2)
        retries = 0
        deadline = time.monotonic() + 20
        while proc.poll() is None:
            assert time.monotonic() < deadline, "out-of-order DATA extended the deadline"
            peer.sendto(packet(3, 2, b"later"), client)
            try:
                expect(server, client, req)
                retries += 1
            except TimeoutError:
                pass
        assert retries == 4
    assert path.read_bytes() == b"original"


def reject(path):
    path.write_bytes(b"keep")
    for reply, code in [(oack(blksize=17), 8), (oack(timeout=4), 8),
                        (oack(blksize=8, BLKSIZE=8), 8), (b"\0\4\0", 4),
                        (packet(3, 1, bytes(513)), 4), (packet(5, 1, b"missing\0"), None)]:
        with transfer("-g", "-b16", "-l", path, status=1) as (_, _, peer, client, _):
            peer.sendto(reply, client)
            if code is not None:
                assert peer.recv(1024).startswith(packet(5, code))
        assert path.read_bytes() == b"keep"
    for options in [[], ["-g", "-p"], ["-g", "-b65565"], ["-g", "-t256"],
                    ["-g", "-r", "a" * 510], ["-g", "-m", "mail"]]:
        proc = subprocess.run([*CLIENT, *options, "-l", path, "127.0.0.1", "1"],
                              timeout=2, capture_output=True)
        assert proc.returncode == 1 and not proc.stdout and proc.stderr
        assert path.read_bytes() == b"keep"


with tempfile.TemporaryDirectory() as root:
    target = Path(root, "target")
    download(target)
    uploads(target)
    netascii(target)
    reject(target)
    bounded_retry(target)
print("TFTP client passed independent binary, timer, TID, option and netascii exchanges.")
