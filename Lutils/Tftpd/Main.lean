-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Tftp.Udp
import Lutils.Shared.CopyFile
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet
import Lutils.Tftpd.Access

namespace Lutils.Tftp
open Std.Net
open Std.Async.UDP (Socket)

private structure Datagram where
  bytes : ByteArray
  ip : ByteArray
  port : Nat

private inductive OpenFailure where
  | missing | exists | denied

@[extern "lu_tftpd_receive"] private opaque inherited : IO Datagram
@[extern "lu_tftpd_openat"] private opaque openAt (parent : UInt32)
    (name : @& String) (directory create : Bool) : IO (Except OpenFailure UInt32)

private def unpackIP (ip : ByteArray) : Option IPAddr :=
  match ip.data.toList with
  | [a, b, c, d] => some (.v4 (.ofParts a b c d))
  | [a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p] =>
    let part := fun x y => (word x y).val.toUInt16
    some (.v6 (.ofParts (part a b) (part c d) (part e f) (part g h)
      (part i j) (part k l) (part m n) (part o p)))
  | _ => none

private def failOpen : OpenFailure → Fault
  | .missing => .missing
  | .exists => .exists
  | .denied => .access

private def readSource (parent : UInt32) (name : String) (mode : Mode) :
    IO (Except Fault ByteArray) := do
  match ← openAt parent name false false with
  | .error failure => return .error (failOpen failure)
  | .ok fd =>
    try
      Descriptor.withFd fd fun input => do
        let st ← CopyFile.stat input
        unless st.regular && st.links == 1 do return .error .access
        return .ok (← readPayload mode (CopyFile.readChunk input))
    catch _ => return .error .full

private def storeNew (parent : UInt32) (name : String) (bytes : ByteArray) :
    IO (Option Fault) := do
  match ← openAt parent name false true with
  | .error failure => return some (failOpen failure)
  | .ok fd =>
    try
      Descriptor.withFd fd (checkClose := true) fun output => CopyFile.writeChunk output bytes
      return none
    catch _ => return some .full

/-- The parent directory stays pinned across negotiation and the upload.
A preliminary check gives an immediate error for an existing file. The
exclusive create at commit enforces this even if a new file appeared. -/
private def transfer (s : Socket) (peer : SocketAddress) (req : Request)
    (parent : UInt32) (leaf : String) : IO Unit := do
  match req.direction with
  | .read =>
    let data ← match ← readSource parent leaf req.mode with
      | .error e => abortTransfer s peer e
      | .ok data => pure data
    match offer req (some data.size) with
    | .error e => abortTransfer s peer e
    | .ok (options, cfg) =>
      unless options.isEmpty do
        discard <| exchange s peer (.oack options) cfg.timeout (acknowledge 0)
      sendFile s peer cfg data
  | .write =>
    match ← openAt parent leaf false false with
    | .ok fd =>
      Descriptor.withFd fd fun _ => pure ()
      abortTransfer s peer .exists
    | .error .missing => pure ()
    | .error _ => abortTransfer s peer .access
    match offer req none with
    | .error e => abortTransfer s peer e
    | .ok (options, cfg) =>
      if cfg.size.getD 0 > capacity then abortTransfer s peer .full
      let initial := if options.isEmpty then Packet.ack 0 else .oack options
      receiveFile s peer req.mode cfg initial none (storeNew parent leaf)

private def walk (s : Socket) (peer : SocketAddress) (req : Request)
    (parent : UInt32) : List String → IO Unit
  | [] => abortTransfer s peer .access
  | [leaf] => transfer s peer req parent leaf
  | dir :: next :: rest => do
    match ← openAt parent dir true false with
    | .error e => abortTransfer s peer (failOpen e)
    | .ok fd => Descriptor.withFd fd fun child => walk s peer req child (next :: rest)

private def serve (root : UInt32) (policy : Access) (localIP : Option IPAddr)
    (data : ByteArray) (peer : SocketAddress) : IO Unit := do
  let s ← Socket.mk
  if let some ip := localIP then s.bind (address 0 ip)
  match decode data with
  | .error e => abortTransfer s peer e
  | .ok (.error ..) => return ()
  | .ok (.request req) =>
    match authorize policy req with
    | .error e => abortTransfer s peer e
    | .ok parts => walk s peer req root parts
  | .ok _ => abortTransfer s peer .illegal

structure Server where
  root : String
  policy : Access
  listen : Option SocketAddress
  once : Bool

open scoped TextApplet in
def parseServer (args : List String) : Except String Server := do
  let opts ← cli% args ["-r", "-c", "--listen", "--once", "-p" : required, "-a" : required]
  if opts.has "-r" && opts.has "-c" then throw "choose one of -r or -c"
  let root ← match opts.operands with
    | [] => pure "."
    | [path] => pure path
    | _ => throw "expected a single root directory"
  let policy := if opts.has "-c" then Access.create else .readOnly
  unless opts.has "--listen" do
    if opts.has "--once" || !opts.options.isEmpty then throw "expected --listen"
    return ⟨root, policy, none, true⟩
  let some port := (opts.get "-p" "69").toNat? | throw "invalid port"
  unless port ≤ 65535 do throw "port out of range"
  let host := opts.get "-a" "127.0.0.1"
  let some ip := (IPv4Addr.ofString host).map IPAddr.v4 <|> (IPv6Addr.ofString host).map IPAddr.v6
    | throw "expected a numeric listen address"
  return ⟨root, policy, some (address port.toUInt16 ip), opts.has "--once"⟩

def Server.run (server : Server) : IO Unit := do
  Descriptor.withFd (← CopyFile.openDirectory server.root) fun root => do
    match server.listen with
    | none =>
      let datagram ← inherited
      let some ip := unpackIP datagram.ip | throw (IO.userError "unknown address family")
      serve root server.policy none datagram.bytes (address datagram.port.toUInt16 ip)
    | some endpoint =>
      let listener ← Socket.mk
      listener.bind endpoint
      if endpoint.port == 0 then
        let err ← IO.getStderr
        err.putStrLn s!"tftpd: listening on port {(← listener.getSockName).port}"
        err.flush
      repeat
        let (data, some peer) ← (listener.recv 65536).block | continue
        try
          serve root server.policy (some endpoint.ipAddr) data peer
        catch e =>
          if server.once then throw e
          IO.eprintln s!"tftpd: {e}"
        if server.once then break

#guard (parseServer []).toOption.map (·.policy) == some .readOnly
#guard (parseServer ["-c", "/srv"]).toOption.map (·.policy) == some .create
#guard [["-c", "-r"], ["--once"], ["-a", "0.0.0.0"], ["--listen", "-p65536"], ["a", "b"]].all
  fun args => (parseServer args).toOption.isNone

end Lutils.Tftp

namespace Lutils

def runTftpd : Applet :=
  TextApplet.run "tftpd [-r|-c] [--listen [-a IP] [-p PORT] [--once]] [DIR]" fun args => do
    (← IO.ofExcept (Tftp.parseServer args)).run
    return exitOk

abbrev TftpdApplet := AppletTag "tftpd" runTftpd

end Lutils
