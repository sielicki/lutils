<!-- SPDX-License-Identifier: Apache-2.0 -->
# DHCPv4 in Lean

Import `Lutils.Shared.Dhcp.Client` for the full library, or a lower layer
from [the shared modules](../Lutils/Shared/Dhcp) for a narrower dependency.
All definitions live under `Lutils.Dhcp`. The library consumes UDP payloads
as `List UInt8`. It has no applet, network calls, native bindings, clock,
random generator or interface configuration.

## Picking a decoder

| Entry point | What it checks and retains |
| --- | --- |
| `Header.codec.read` | Exactly 236 BOOTP header bytes, with the remaining bytes returned separately. Integers use network order. The 16, 64 and 128 byte arrays preserve all padding. |
| `Field.parse` | One PAD/TLV/END stream. Each TLV has its own one-byte length. Unknown codes and empty values survive. END is required and only zero padding may follow. |
| `Packet.parse` | The header, four-byte DHCP cookie and primary options field. This is the lossless framing layer. |
| `Packet.aggregate` | Option 52 selects the extra fields. Each selected field must parse independently. Reject nested overload. |
| `Message.parse` | The full validation path, including option values, message direction, address fields, hardware length, timer consistency for offers and grants, and a 65,507-byte IPv4 UDP payload ceiling. |

A successful `Message` contains the original packet and its checked
`Parameters`. Use `Message.encode` to recover the exact bytes, including
unknowns, split boundaries and padding. To construct fresh messages use
`Message.build` with a `Header` and `Parameters`. The builder emits the
message type first, splits long options at 255 octets, pads to at least
300 bytes and validates the result. It uses only the primary field.
Use `Packet` and `Message.check` for custom options or explicit overload.

The field order for [RFC 3396](https://www.rfc-editor.org/rfc/rfc3396#section-5)
is options, file, then sname. The two fixed fields occur in the opposite
order on the wire. `lookup` concatenates matching fragments before decoding
their value, including splits inside an address. It distinguishes a missing
option from an empty payload. Unselected BOOTP fields remain opaque.

## Supported values and checks

The eight base message types and request modes follow
[RFC 2131](https://www.rfc-editor.org/rfc/rfc2131#section-4).
`Parameters.parse` handles these [RFC 2132](https://www.rfc-editor.org/rfc/rfc2132)
values after aggregation.

| Codes | Interpretation |
| --- | --- |
| 1, 28, 50, 54 | Subnet mask, broadcast, requested address and server ID, each exactly four octets |
| 3, 6, 42 | Nonempty lists of routers, DNS and NTP servers, in order |
| 12, 15, 56, 60, 66, 67 | Nonempty host, domain, message, vendor class, TFTP server and bootfile octet strings |
| 51, 58, 59 | Lease duration, T1 and T2 as unsigned 32-bit seconds |
| 53 | DISCOVER through INFORM, one octet |
| 55, 61 | Nonempty parameter request list and client ID of at least two octets |
| 57 | Maximum message size, two octets and at least 576 |

A supplied subnet mask must precede routers. Ethernet uses a six-byte
address unless the hardware length is zero, which requires a client ID.
Reserved flag bits survive decoding. Only the broadcast bit affects routing.
The terminal messages DECLINE, RELEASE and NAK use explicit option lists,
including opaque relay-agent information. Other message types tolerate
unknown extensions. An ACK with zero yiaddr can answer INFORM without
granting a lease.

For REQUEST, the valid combinations are as follows.

| Origin | ciaddr | Requested IP | Server ID | Destination |
| --- | --- | --- | --- | --- |
| Selected offer | zero | offered | selected | broadcast |
| Remembered lease | zero | remembered | absent | broadcast |
| Renewal | current | absent | absent | original server |
| Rebinding | current | absent | absent | broadcast |

For server replies, `destination` uses the request header. A relay receives
the reply on port 67. Otherwise NAK is broadcast, an existing ciaddr takes
priority, and the broadcast flag or link address determines delivery to a
new client on port 68.

## Driving the client

1. Call `State.start` with monotonic milliseconds, a fresh transaction ID
   and optionally a remembered IP. A transition returns a state and an
   effect. Convert outgoing transmissions with `Transmission.build`.
2. Feed a UDP payload to `State.input`, or a checked message to
   `State.receive`. The first matching offer wins. The strict identity
   policy compares the transaction, hardware type, significant hardware
   bytes and the complete optional client ID, including its presence.
   This requires the [RFC 6842 echo](https://www.rfc-editor.org/rfc/rfc6842#section-3)
   from a server when the client sends an ID.
3. An initial ACK triggers a probe. Report the result to
   `State.probeResult`. A conflict sends DECLINE and delays discovery by
   ten seconds. An accepted NAK stops use of the lease.
4. Call `State.tick` at lease deadlines and after wakeup. Supply a fresh
   transaction ID for a new request. Use `State.current` to query a usable
   lease. It excludes tentative and expired addresses even between ticks.
   `State.release` forgets the lease and requests unicast RELEASE if live.

A finite lease starts when REQUEST is sent. Default T1 and T2 are exactly
one half and seven eighths of the duration, respectively. Milliseconds
preserve that distinction for a one-second lease. Explicit timers must
produce strictly increasing deadlines after transmission and before expiry.
The all-ones duration means infinity and ignores timer hints. The caller
owns scheduling, transmission, retry limits and randomness. `backoff`
accepts a jitter sample for discovery. `retryAt` computes extension retries
without sleeping past a phase change. No background work runs.

## Evidence and limits

The proofs beside the code are listed in [the proof guard](../Lutils/Proofs.lean).
The guard checks transitive axioms, and the repository's verification job
reports each theorem. The fixed-width codecs prove both suffix laws.
`Field.parse_iff`, `Packet.parse_iff` and `Message.parse_iff` prove both
directions of byte recovery over arbitrary inputs. Other statements cover
fragmentation, request classification, deadlines, identity rejection,
lease visibility and selected state transitions.

The executable `#guard` examples include hand-written DISCOVER and
overloaded OFFER vectors, malformed TLVs and options, and a client exchange
through rebinding and release. These are separate regression evidence.
The theorems do not prove full RFC conformance, interoperability or liveness.
There is no DHCPv6, BOOTP vendor-area interpreter, server allocation
database, relay implementation, option authentication or network policy.
The caller must handle address conflicts, packet provenance, route and
subnet policy, and any effects on the host.
