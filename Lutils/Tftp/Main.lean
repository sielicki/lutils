-- SPDX-License-Identifier: Apache-2.0
import Std.Async.DNS
import Lutils.Shared.ByteUnits
import Lutils.Shared.Tftp.Udp
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet

namespace Lutils.Tftp
open Std.Net
open Std.Async.UDP (Socket)

structure Client where
  host : String
  port : UInt16
  path : String
  request : Request
  querySize : Bool

private def checkRequestSize (r : Request) : Except String Request :=
  if (Packet.request r).encode.size ≤ maxRequestBytes then .ok r
  else .error s!"request exceeds {maxRequestBytes} bytes"

open scoped TextApplet in
def parseClient (args : List String) : Except String Client := do
  let opts ← cli% args ["-g", "-p", "-l" : required, "-r" : required,
    "-b" : required, "-m" : required, "-t" : required, "--tsize"]
  if opts.has "-g" == opts.has "-p" then throw "choose one of -g or -p"
  let direction := if opts.has "-g" then Direction.read else .write
  let (host, raw) ← match opts.operands with
    | [host] => pure (host, toString servicePort)
    | [host, port] => pure (host, port)
    | _ => throw "expected HOST [PORT]"
  unless validField host do throw "invalid host"
  let port ← parsePort raw (allowZero := false)
  let remote := opts.get "-r" (opts.get "-l" "")
  let path := opts.get "-l" ((remote.splitOn "/").getLast?.getD "")
  unless validField remote && !path.isEmpty do throw "expected a filename"
  let mode ← match (opts.get "-m" "octet").toLower with
    | "octet" | "binary" => pure Mode.octet
    | "netascii" | "ascii" => pure Mode.netascii
    | _ => throw "invalid transfer mode"
  let mut options : Fields := []
  for (flag, key) in [("-b", "blksize"), ("-t", "timeout")] do
    if opts.options.any (·.1 == flag) then
      let text := opts.get flag ""
      let some n := text.toNat? | throw s!"invalid {key}"
      unless accepts direction key n n do throw s!"invalid {key}"
      options := options ++ [(key, toString n)]
  let request ← checkRequestSize ⟨direction, remote, mode, options⟩
  return ⟨host, port, path, request, opts.has "--tsize"⟩

def Client.makeRequest (c : Client) (length : Nat) : Except String Request := do
  let r := c.request
  unless c.querySize do return r
  let n := if r.direction == .read then 0 else length
  checkRequestSize { r with options := r.options ++ [("tsize", toString n)] }

private def first (r : Request) (packet : Packet) : Response Start :=
  match start r packet with
  | .failed e => .reject e
  | .ignore => .wait
  | .receiving config b =>
    if config.size.getD 0 > capacity then .reject .full else .take (.receiving config b)
  | .sending config => .take (.sending config)

private def readChunkBytes : USize := (32 * ByteUnits.bytesPerKiB).toUSize

private def source (c : Client) : IO ByteArray := do
  if c.request.direction == .read then return ByteArray.empty
  if c.path == "-" then
    let stream ← IO.getStdin
    readPayload c.request.mode (stream.read readChunkBytes)
  else
    IO.FS.withFile c.path .read fun h => readPayload c.request.mode (h.read readChunkBytes)

private def storeFile (path : String) (bytes : ByteArray) : IO (Option Fault) := do
  try
    if path == "-" then writeStdout bytes else IO.FS.writeBinFile path bytes
    return none
  catch _ => return some .full

def Client.run (c : Client) : IO Unit := do
  let payload ← source c
  let req ← IO.ofExcept (c.makeRequest payload.size)
  let ips ← (Std.Async.DNS.getAddrInfo c.host (toString c.port)).block
  let some ip := ips[0]? | throw (IO.userError "no address for host")
  let socket ← Socket.mk
  let (peer, response) ← exchange socket (address c.port ip) (.request req) none (first req) false
  match response with
  | .sending config => sendFile socket peer config payload
  | .receiving config initial =>
    receiveFile socket peer req.mode config (.ack 0) initial (storeFile c.path)
  | _ => throw (IO.userError "invalid initial response")

#guard (parseClient ["-g", "-rx", "host"]).toOption.map (·.port) == some 69
-- A maximum-length bare request no longer fits after adding tsize.
#guard
  let name := String.ofList (List.replicate 503 'x')
  match parseClient ["-g", "-r", name, "--tsize", "host"] with
  | .error _ => false
  | .ok c => (c.makeRequest 0).toOption.isNone
#guard (parseClient ["-g", "-r", "boot/image", "host"]).toOption.map (·.path) == some "image"
#guard (parseClient ["-p", "-lin", "-b8", "-t1", "host", "1069"]).toOption.map
    (·.request.options) == some [("blksize", "8"), ("timeout", "1")]
#guard [["-g", "-p", "-lx"], ["-g", "-b7", "-rx"], ["-g", "-t0", "-rx"],
    ["-g", "-mfoo", "-rx"], ["-p"]].all fun args =>
      (parseClient (args ++ ["host"])).toOption.isNone

end Lutils.Tftp

namespace Lutils

def runTftp : Applet :=
  TextApplet.run "tftp (-g|-p) [-l LOCAL] [-r REMOTE] [-b SIZE] [-m octet|netascii] [-t SECS] [--tsize] HOST [PORT]" fun args => do
    (← IO.ofExcept (Tftp.parseClient args)).run
    return exitOk

abbrev TftpApplet := AppletTag "tftp" runTftp

end Lutils
