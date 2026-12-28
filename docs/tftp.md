<!-- SPDX-License-Identifier: Apache-2.0 -->
# Trivial File Transfer Protocol

Use TFTP only on trusted networks. It sends files in cleartext, authenticates
neither endpoint and provides no cryptographic integrity check. A transfer ID
is a UDP port and protects against accidental mixing of sessions.

## Client

```sh
tftp -g -r boot/image -l image 127.0.0.1 1069
tftp -p -l image -r upload -b 1428 --tsize 127.0.0.1 1069
tftp -g -m netascii -r motd -l - 127.0.0.1
```

Choose one of `-g` (download) and `-p` (upload). The default port is 69.
Specify at least one file. The remote name defaults to the local path and
the local name to the last component of the remote path. Use `-l -` for
standard input or output. The client opens the destination for writing
only after receiving and validating the final block. A successful download
replaces the local file. A write error can leave partial output.

## Daemon

```sh
tftpd --listen -p 1069 /srv/tftp
tftpd --listen -a 127.0.0.1 -p 1069 --once -c /srv/incoming
```

By default `tftpd [-r|-c] [DIR]` takes a single request from a UDP
socket on standard input, as supplied by inetd. It opens a fresh socket
for the transfer. The default root is the current directory. Use a dedicated,
unprivileged account and a root containing only files meant for transfer.
Configure the account and logging in the supervisor. The BusyBox `-u`
and `-l` flags are unsupported.

`--listen` provides a serial standalone listener. Its default endpoint is
`127.0.0.1:69`. Use `-a` for a numeric bind address and `-p` for the port.
Port zero selects an ephemeral port and prints it on standard error.
`--once` exits after the first request. A long transfer holds the listener
until that session finishes.

The default and `-r` are read-only. `-c` also accepts uploads of new files.
The daemon rejects absolute paths, empty components, names starting with
a dot, backslashes and nonprintable characters. It opens one component
at a time relative to the pinned directory descriptor without following
symlinks. Downloads require a regular file with one hard link. Uploads
create a private file exclusively after the final block is validated.
There is no overwrite mode. A storage error can leave a partial file.

The path checks and read-only policy have Lean proofs. The two native
bindings implement the inherited socket read and descriptor-relative open.
Loopback tests cover symlinks, hard links, directory traversal, a competing
file creation during upload, duplicate blocks and cross-command transfers.

## Wire protocol

The shared Lean modules under [Lutils/Shared/Tftp](../Lutils/Shared/Tftp)
use network byte order. They implement the following rules.

- [RFC 1350](https://www.rfc-editor.org/rfc/rfc1350) defines read and
  write requests, DATA, ACK and ERROR. The default mode is octet (binary).
  In netascii mode LF becomes CR LF and a literal CR becomes CR NUL.
  The receiver carries an unfinished CR across packet boundaries and
  rejects an invalid or incomplete escape. Mail mode is unsupported.
- [RFC 2347](https://www.rfc-editor.org/rfc/rfc2347) adds option pairs and
  OACK. Requests are limited to 512 bytes. Field names and values use
  printable ASCII. Mode and option names are case insensitive. Options
  cannot repeat. A read acknowledges OACK with ACK 0, a write with DATA 1.
  A peer ignoring all options can go straight to DATA 1 or ACK 0.
- [RFC 2348](https://www.rfc-editor.org/rfc/rfc2348) allows `-b SIZE` from
  8 to 65464 bytes, with a default of 512. A peer can reduce this value.
- [RFC 2349](https://www.rfc-editor.org/rfc/rfc2349) adds `-t SECS` from
  1 to 255 and `--tsize`. A negotiated timeout must match the request.
  A download queries size with zero. An upload declares its size.
  This implementation counts wire bytes including netascii expansion.
- Transfers use stop-and-wait. The shared negotiation code can answer
  [RFC 7440](https://www.rfc-editor.org/rfc/rfc7440) window requests with
  one. It does not pipeline blocks.

The initial reply establishes the peer port. A wrong transfer ID gets
ERROR 5. Only the expected block advances a receiver. A duplicate DATA
packet can repeat its ACK, while a duplicate ACK cannot trigger another DATA.
The wire number wraps to zero after 65535. As with other 16-bit sequence
protocols, a packet delayed by a whole cycle is indistinguishable by number.
A short block ends the file, so a multiple of the block size requires an
empty terminator. The receiver briefly waits to re-acknowledge that terminator.

Transfers are buffered in memory and capped at 64 MiB of wire data.
There are five attempts per exchange. Without a negotiated timeout the
wait starts at 500 ms and doubles up to four seconds. Unrelated datagrams
do not restart the timer.

## Verification boundary

`Lutils/Proofs.lean` checks transitive assumptions. Theorems cover the
binary ACK and DATA codecs, option limits, netascii round trips and splits,
block numbering and termination, peer matching, exact size and progress.
`transfer_roundtrip` reconstructs arbitrary bytes for any legal block size
by encoding, decoding and accepting the ordered DATA stream. This models
a lossless channel. It does not prove delivery over UDP, correct syscall
behavior, or eventual completion under packet loss.

CI complements those proofs with independent UDP transcripts, simulated
packet loss, duplication, wrong ports and reordering, invalid options and
binary and text boundaries. The command corpus compares files, streams,
exit status and exact datagrams against the pinned BusyBox build.
