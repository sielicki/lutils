-- SPDX-License-Identifier: Apache-2.0
import Std.Async.UDP
import Std.Async.Timer
import Lutils.Shared.Tftp.Session

namespace Lutils.Tftp
open Std.Net
open Std.Async (Selectable Selector)
open Std.Async.UDP (Socket)

/-- RFC 1350 assigns the initial request port. Transfer sockets use their own ports. -/
def servicePort : UInt16 := 69

/-- Reserve a full UDP datagram so a long packet cannot appear valid after truncation. -/
def datagramCapacity : UInt64 := UInt16.size.toUInt64

/-- Port zero is useful only when asking the OS to assign a local port. -/
def parsePort (raw : String) (allowZero : Bool) : Except String UInt16 := do
  let some n := raw.toNat? | throw "invalid port"
  unless (allowZero || n != 0) && n < UInt16.size do throw "port out of range"
  return n.toUInt16

#guard (parsePort "65535" false).toOption == some 65535
#guard (parsePort "65536" true).toOption.isNone
#guard (parsePort "0" false).toOption.isNone && (parsePort "0" true).toOption == some 0

private def maxAttempts : Nat := 5

def address (port : UInt16) : IPAddr → SocketAddress
  | .v4 ip => .v4 ⟨ip, port⟩
  | .v6 ip => .v6 ⟨ip, port⟩

def send (s : Socket) (peer : SocketAddress) (p : Packet) : IO Unit :=
  (s.send p.encode (some peer)).block

def abortTransfer {α} (s : Socket) (peer : SocketAddress) (fault : Fault) : IO α := do
  send s peer fault.packet
  throw (IO.userError fault.message)

/-- Race the datagram against an absolute deadline. Unrelated traffic
cannot extend a timeout. The selector unregisters the losing operation. -/
private def untilDeadline (s : Socket) (deadline : Nat) :
    IO (Option (ByteArray × SocketAddress)) := do
  let now ← IO.monoMsNow
  if deadline ≤ now then return none
  let alarm ← (Selector.sleep (.ofNat (deadline - now))).block
  let event := Selectable.one (α := Option (ByteArray × Option SocketAddress)) #[
    .case (s.recvSelector datagramCapacity) (fun msg => pure (some msg)),
    .case alarm (fun _ => pure none)]
  let some (bytes, some peer) ← event.block | return none
  return some (bytes, peer)

/-- The client accepts the first valid reply from the selected host at
a new port. Thereafter the port is fixed for both directions. -/
def exchange {α : Type} (s : Socket) (peer : SocketAddress) (out : Packet)
    (timeout : Option Seconds) (inspect : Packet → Response α) (locked := true) :
    IO (SocketAddress × α) := do
  for retry in [:maxAttempts] do
    send s peer out
    let deadline := (← IO.monoMsNow) + waitMillis timeout retry
    repeat
      let some (datagram, source) ← untilDeadline s deadline | break
      unless samePeer (source.ipAddr == peer.ipAddr) (if locked then some peer.port else none)
          source.port do
        send s source Fault.unknownId.packet
        continue
      let packet ← match decode datagram with
        | .ok p => pure p
        | .error reason => abortTransfer s source reason
      if let .error code message := packet then
        throw (IO.userError s!"remote error {code.val}: {message}")
      match inspect packet with
      | .take a => return (source, a)
      | .wait => continue
      | .repeatAck => send s peer out
      | .reject reason => abortTransfer s source reason
  throw (IO.userError "transfer timed out")

/-- Limit the input during reading, including expansion of netascii escapes. -/
def readPayload (mode : Mode) (readChunk : IO ByteArray) : IO ByteArray := do
  let mut wire := ByteArray.empty
  repeat
    let bytes ← readChunk
    if bytes.isEmpty then break
    let part := toWire mode bytes
    if wire.size + part.size > capacity then throw (IO.userError "TFTP transfer exceeds 64 MiB")
    wire := wire ++ part
  return wire

def sendFile (s : Socket) (peer : SocketAddress) (config : Settings) (source : ByteArray) :
    IO Unit := do
  for i in [:packetCount config.block source.size] do
    let packet := dataAt config.block source i
    discard <| exchange s peer packet config.timeout (acknowledge (nextDataNumber i))

/-- Wait briefly for retransmission of a final packet whose ACK was lost.
Never repeat the filesystem operation. -/
private def dally (s : Socket) (peer : SocketAddress) (block : Word) (payload : ByteArray)
    (timeout : Option Seconds) : IO Unit := do
  let deadline := (← IO.monoMsNow) + dallyMillis timeout
  repeat
    let some (bytes, source) ← untilDeadline s deadline | break
    if source != peer then
      send s source Fault.unknownId.packet
    else if let .ok (.data n b) := decode bytes then
      if n == block && b == payload then send s peer (.ack block)

/-- The first data packet may already have arrived instead of an OACK.
Validate the entire transfer and commit exactly once before the final ACK. -/
def receiveFile (s : Socket) (peer : SocketAddress) (mode : Mode) (config : Settings)
    (firstReply : Packet) (initial : Option ByteArray)
    (commit : ByteArray → IO (Option Fault)) : IO Unit := do
  let mut rx : Receiver := {}
  let mut out := ByteArray.empty
  let mut pending := initial
  let mut reply := firstReply
  repeat
    let b ← match pending with
      | some b => pure b
      | none => Prod.snd <$> exchange s peer reply config.timeout (rx.inspect config)
    pending := none
    let (next, chunk, final) ← match rx.advance mode config b with
      | .ok step => pure step
      | .error e => abortTransfer s peer e
    rx := next
    out := out ++ chunk
    let number := serial rx.done
    reply := .ack number
    if final then
      if let some failure ← commit out then abortTransfer s peer failure
      send s peer reply
      dally s peer number b config.timeout
      break

end Lutils.Tftp
