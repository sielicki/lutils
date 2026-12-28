-- SPDX-License-Identifier: Apache-2.0
import Std.Async.DNS
import Std.Async.TCP
import Lutils.Shared.TextApplet
import Lutils.Whois.Protocol

namespace Lutils
namespace Whois

open Std.Net
open Std.Async.TCP.Socket (Client)

private def maxResponseMiB : Nat := 8
private def maxResponseBytes : Nat := maxResponseMiB * 1024 * 1024

/-- Count the initial server and each referral, excluding retries on the same server. -/
private def maxServersPerQuery : Nat := 9

private def address (port : UInt16) : IPAddr → SocketAddress
  | .v4 ip => .v4 ⟨ip, port⟩
  | .v6 ip => .v6 ⟨ip, port⟩

private def connect (server : Server) : IO Client := do
  let ips ← (Std.Async.DNS.getAddrInfo server.host (toString server.port)).block
  let mut failure := IO.userError s!"no address for {server.host}"
  for ip in ips do
    let socket ← Client.mk
    try
      (socket.connect (address server.port ip)).block
      return socket
    catch e =>
      socket.close
      failure := e
  throw failure

private def exchange (server : Server) (request : String) : IO Reply := do
  putStr s!"[Querying {server.host}:{server.port} '{request}']\n"
  let socket ← connect server
  try
    (socket.send (request ++ "\r\n").toUTF8).block
    let mut bytes := ByteArray.empty
    repeat
      let some chunk ← (socket.recv? ByteChunkSize.sixtyFourKiB.value.toUInt64).block | break
      if bytes.size + chunk.size > maxResponseBytes then
        throw (IO.userError s!"WHOIS response exceeds {maxResponseMiB} MiB")
      bytes := bytes ++ chunk
    return parseReply bytes
  finally
    socket.close

private def lookup (query : Query) (intermediate : Bool) (server : Server)
    (visited : List String) : Nat → IO Unit
  | 0 => throw (IO.userError "too many WHOIS referrals")
  | remaining + 1 => do
    let first ← exchange server query.val
    let reply ← match first.record with
      | .missing => exchange server ("domain " ++ query.val)
      | _ => pure first
    let next ← IO.ofExcept (nextServer server visited reply.record)
    if intermediate || next.isNone then
      putStr s!"[{server.host}]\n"
      writeStdout reply.body
    if let some host := next then
      putStr s!"[Redirected to {host}]\n"
      lookup query intermediate { host } (server.host.toLower :: visited) remaining

end Whois

def runWhois : Applet :=
  TextApplet.run "whois [-i] [-h SERVER] [-p PORT] NAME..." fun args => do
    let cmd ← IO.ofExcept (Whois.parse args)
    for query in cmd.queries do
      Whois.lookup query cmd.intermediate cmd.server [] Whois.maxServersPerQuery
    return exitOk

abbrev WhoisApplet := AppletTag "whois" runWhois

end Lutils
