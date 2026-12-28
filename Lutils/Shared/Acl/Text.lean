-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Acl.Entries

namespace Lutils.Acl

private def readBit : Nat := 2
private def writeBit : Nat := 1
private def executeBit : Nat := 0

private def parseBits (s : String) : Option Nat := do
  guard (!s.isEmpty && s.length ≤ "rwx".length)
  let mut bits := 0
  for c in s.toList do
    let bit ← match c with
      | 'r' => some (1 <<< readBit)
      | 'w' => some (1 <<< writeBit)
      | 'x' => some (1 <<< executeBit)
      | '-' => some 0
      | _ => none
    guard (bits &&& bit == 0)
    bits := bits ||| bit
  return bits

def permissions (bits : Nat) : String :=
  String.ofList [if bits.testBit readBit then 'r' else '-',
    if bits.testBit writeBit then 'w' else '-', if bits.testBit executeBit then 'x' else '-']

private def octal (byte : UInt8) : Option Nat := do
  guard (48 ≤ byte && byte ≤ 55)
  return byte.toNat - 48

-- Octal escapes represent bytes of the account name, including UTF-8 continuations.
private def unquote : List UInt8 → ByteArray → Option String
  | [], name => String.fromUTF8? name
  | 92 :: a :: b :: c :: rest, name => do
    let n := (← octal a) * 64 + (← octal b) * 8 + (← octal c)
    guard (0 < n && n < 256)
    unquote rest (name.push n.toUInt8)
  | 92 :: _, _ => none
  | c :: rest, name => unquote rest (name.push c)

private def quote (name : String) : String := Id.run do
  let mut out := ""
  for c in name.toList do
    if c.isWhitespace || ",:#\\".contains c then
      let n := c.toNat
      out := out ++ s!"\\{n / 64}{n / 8 % 8}{n % 8}"
    else out := out.push c
  return out

private def parseEntry (s : String) : Option (Entry String) := do
  let fields := (s.splitOn ":").map (·.trimAscii.copy)
  let (kind, name, perms) ← match fields with
    | [kind, name, perms] => some (kind, name, perms)
    | [kind, perms] =>
      if ["m", "mask", "o", "other"].contains kind then some (kind, "", perms) else none
    | _ => none
  let name ← unquote name.toUTF8.data.toList ByteArray.empty
  let tag : Tag String ← match kind with
    | "user" | "u" => some (if name.isEmpty then Tag.owner else .user name)
    | "group" | "g" => some (if name.isEmpty then Tag.owningGroup else .group name)
    | "mask" | "m" => if name.isEmpty then some Tag.mask else none
    | "other" | "o" => if name.isEmpty then some Tag.other else none
    | _ => none
  return ⟨tag, ← parseBits perms⟩

/-- Parse short, comma-separated input or long entries with end-of-line comments. -/
def parse (text : String) : Option (List (Entry String)) := do
  guard (!text.contains '\x00')
  let lines := (text.splitOn "\n").map fun s => ((s.splitOn "#").headD "").trimAscii.copy
  let fields := (lines.filter (!·.isEmpty)).flatMap (·.splitOn ",")
  guard (!fields.isEmpty)
  fields.mapM parseEntry

def mapQualifierM [Monad m] (f : Bool → α → m β) (e : Entry α) : m (Entry β) := do
  let tag : Tag β ← match e.tag with
    | .owner => pure Tag.owner
    | .user id => pure (Tag.user (← f false id))
    | .owningGroup => pure Tag.owningGroup
    | .group id => pure (Tag.group (← f true id))
    | .mask => pure Tag.mask
    | .other => pure Tag.other
  return ⟨tag, e.bits⟩

private def formatEntry (short : Bool) (mask : Nat) (e : Entry String) : String :=
  let (kind, name) := match e.tag with
    | .owner => ("user", "")
    | .user name => ("user", quote name)
    | .owningGroup => ("group", "")
    | .group name => ("group", quote name)
    | .mask => ("mask", "")
    | .other => ("other", "")
  let tag := if short then (kind.take 1).copy else kind
  let text := s!"{tag}:{name}:{permissions e.bits}"
  let effective := e.bits &&& mask
  if !short && e.tag.masked && effective != e.bits then
    text ++ "\t#effective:" ++ permissions effective
  else text

def renderLines (short : Bool) (entries : List (Entry String)) : List String :=
  let mask := ((entries.find? (·.tag == .mask)).map (·.bits)).getD permissionMask
  entries.map (formatEntry short mask)

def render (short : Bool) (entries : List (Entry String)) : String :=
  let lines := renderLines short entries
  if short then ",".intercalate lines else "\n".intercalate lines ++ "\n"

#guard (parse "u::wr, g:foo\\040bar:r, m::r-x, o:---").map (render true) ==
  some "u::rw-,g:foo\\040bar:r--,m::r-x,o::---"
#guard (parse "user::rw-\ngroup::r-x\t#effective:r--\nmask::r--\nother::---\n").map
  (render true) == some "u::rw-,g::r-x,m::r--,o::---"
#guard (parse "d:u::rwx").isNone
#guard (parse "u:bad\\000name:rw-").isNone
#guard (parse "u:\\303\\251:r").map (render true) == some "u:é:r--"
#guard parse "u:\\303\\251:r" == parse "u:é:r"
#guard (parse "u:\\377:r").isNone
#guard (parse "o:123:rwx").isNone
#guard (parse "g::rr").isNone

end Lutils.Acl
