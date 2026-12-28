-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli

namespace Lutils.Whois

def validName (name : String) : Bool :=
  !(name.isEmpty || name.contains '\r' || name.contains '\n')

/-- One operand must correspond to exactly one request line. -/
abbrev Query := { name : String // validName name }

theorem Query.singleLine (q : Query) :
    q.val.contains '\r' = false ∧ q.val.contains '\n' = false := by
  have h := q.property
  simp [validName] at h
  grind

private def defaultHost : String := "whois.iana.org"
private def defaultPort : UInt16 := 43

structure Server where
  host : String
  port : UInt16 := defaultPort

structure Command where
  server : Server
  intermediate : Bool
  queries : List Query

open scoped TextApplet in
def parse (args : List String) : Except String Command := do
  let opts ← cli% args ["-i", "-h" : required, "-p" : required]
  let host := opts.get "-h" defaultHost
  unless validName host do throw "invalid server"
  let raw := opts.get "-p" (toString defaultPort)
  let some port := raw.toNat? | throw s!"invalid number '{raw}'"
  unless 0 < port && port < UInt16.size do throw s!"port out of range: {raw}"
  if opts.operands.isEmpty then throw "missing name"
  let queries ← opts.operands.mapM fun name =>
    if h : validName name then pure (⟨name, h⟩ : Query)
    else throw "expected a nonempty, single-line name"
  return ⟨⟨host, port.toUInt16⟩, opts.has "-i", queries⟩

/-- Only a WHOIS field inside a domain record is a referral. -/
inductive Record where
  | missing
  | found
  | referral (host : String)
  deriving DecidableEq

private def maxReferralHostLength : Nat := 254

def Record.addLine (record : Record) (line : String) : Record := Id.run do
  let text := line.trimAscii.copy.toLower
  match record with
  | .missing =>
    return if text.startsWith "domain:" || text.startsWith "domain name:" then .found else .missing
  | .found =>
    for key in ["whois server:", "whois:"] do
      if let some value := text.dropPrefix? key then
        let host := value.trimAscii.copy
        if !host.isEmpty && host.length ≤ maxReferralHostLength &&
            host.toList.all (fun c => c.isAlphanum || c == '.' || c == '-') then
          return .referral host
    return .found
  | .referral _ => return record

structure Reply where
  record : Record := .missing
  body : ByteArray := .empty

private def lineFeed : UInt8 := '\n'.toNat.toUInt8
private def carriageReturn : UInt8 := '\r'.toNat.toUInt8

/-- Normalize line endings for display. WHOIS does not specify a character
encoding, so a non-UTF-8 line must still reach stdout byte for byte. -/
def parseReply (bytes : ByteArray) : Reply := Id.run do
  let mut record := Record.missing
  let mut body := ByteArray.emptyWithCapacity bytes.size
  let mut start := 0
  for h : i in [:bytes.size] do
    let isLF := bytes[i] == lineFeed
    if isLF || i + 1 == bytes.size then
      let stop := if isLF then i else i + 1
      let stop :=
        if stop > start && bytes[stop - 1]? == some carriageReturn then stop - 1 else stop
      let line := bytes.extract start stop
      if let some text := String.fromUTF8? line then
        record := record.addLine text
      body := (body ++ line).push lineFeed
      start := i + 1
  return ⟨record, body⟩

def nextServer (current : Server) (visited : List String) (record : Record) :
    Except String (Option String) :=
  match record with
  | .referral host =>
    if host == current.host.toLower then .ok none
    else if host ∈ visited then .error s!"referral loop at {host}"
    else .ok (some host)
  | _ => .ok none

theorem nextServer_fresh {current : Server} {visited : List String} {r : Record} {host : String}
    (h : nextServer current visited r = .ok (some host)) : host ∉ visited := by
  cases r with
  | missing | found => simp [nextServer] at h
  | referral target =>
    by_cases self : target = current.host.toLower
    · simp [nextServer, self] at h
    by_cases seen : target ∈ visited
    · simp [nextServer, self, seen] at h
    have eq : target = host := by simpa [nextServer, self, seen] using h
    exact eq ▸ seen

#guard (parse ["example.test"]).toOption.any fun c =>
  c.server.host == "whois.iana.org" && c.server.port == 43 && !c.intermediate
#guard (parse ["-i", "-hserver", "-p65535", "a", "--", "-b"]).toOption.any fun c =>
  c.intermediate && c.server.host == "server" && c.server.port == 65535 &&
    c.queries.map Subtype.val == ["a", "-b"]
#guard (parse []).toOption.isNone
#guard (parse ["-p0", "x"]).toOption.isNone
#guard (parse ["-p", "65536", "x"]).toOption.isNone
#guard (parse ["x", "y\r\nz"]).toOption.isNone
#guard (parseReply "whois: ignored.test\r\n".toUTF8).record = .missing
#guard (parseReply "Domain: x\nwhois: bad.test:99\n".toUTF8).record = .found
#guard (parseReply " Domain Name: x\r\n WHOIS Server: NEXT.test \r\nwhois: ignored".toUTF8).record =
  .referral "next.test"
#guard (parseReply "\r\nabc\nlast".toUTF8).body == "\nabc\nlast\n".toUTF8
#guard (nextServer ⟨"A", 43⟩ [] (.referral "a")).toOption == some none
#guard (nextServer ⟨"b", 43⟩ ["a"] (.referral "a")).toOption.isNone

end Lutils.Whois
