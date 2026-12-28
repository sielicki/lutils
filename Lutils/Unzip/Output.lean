-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.Common
import Lutils.Tar.Path
import Lutils.Unzip.Archive

namespace Lutils.Unzip

inductive Action where
  | extract | listing | stdout | test
  deriving BEq

structure Options where
  action : Action
  quiet : Nat
  archive : String
  names : List ByteArray

def parse (args : List String) : Except String Options := do
  let (before, after) := splitDoubleDash args
  let (options, files) := before.partition (fun arg => arg.startsWith "-" && arg != "-")
  let flags := options.flatMap (fun arg => arg.toList.drop 1)
  if let some bad := flags.find? (fun c => !("lpqt".contains c)) then
    throw s!"unsupported option: '-{bad}'"
  let action ← match ['l', 'p', 't'].filter flags.contains with
    | [] => pure Action.extract
    | ['l'] => pure Action.listing
    | ['p'] => pure Action.stdout
    | ['t'] => pure Action.test
    | _ => throw "choose only one of -l, -p or -t"
  let archive :: names := files ++ after | throw "missing archive"
  if action == .extract && archive == "-" then throw "extraction requires a named archive"
  return ⟨action, flags.count 'q', archive, names.map String.toUTF8⟩

private def c1ControlLimit := 0xa0

/-- ZIP names are decoded before display. Only narrow actual ASCII
characters to bytes, and mask the C1 control range separately. -/
private def listingChar (c : Char) : Char :=
  if c.toNat ≤ Ascii.Control.del.byte.toNat then
    if Ascii.isControl c.toNat.toUInt8 then '?' else c
  else if c.toNat < c1ControlLimit then '?'
  else c

def printable (s : String) : String :=
  String.ofList (s.toList.map listingChar)

private def Dos.epoch := 1980
private def Dos.dayBits := 5
private def Dos.monthBits := 4
private def Dos.twoSecondBits := 5
private def Dos.minuteBits := 6
private def Dos.hourBits := 5
private def Dos.timeBits := Dos.twoSecondBits + Dos.minuteBits + Dos.hourBits

private def dosPart (word offset width : Nat) : Nat :=
  (word >>> offset) % (1 <<< width)

-- The date occupies the high word and the time the low word. ZIP stores
-- local wall time, so listing needs no timezone conversion.
private def dosTime (stamp : Nat) : String :=
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  let date := stamp >>> Dos.timeBits
  let day := dosPart date 0 Dos.dayBits
  let month := dosPart date Dos.dayBits Dos.monthBits
  let year := Dos.epoch + (date >>> (Dos.dayBits + Dos.monthBits))
  let hour := dosPart stamp (Dos.twoSecondBits + Dos.minuteBits) Dos.hourBits
  let minute := dosPart stamp Dos.twoSecondBits Dos.minuteBits
  s!"{two month}-{two day}-{year} {two hour}:{two minute}"

def lengthColumnWidth := 9

def Member.listing (entry : Member) : String :=
  padLeft lengthColumnWidth ' ' (toString entry.size) ++ "  " ++ dosTime entry.modified ++
    "   " ++ printable (decodeLossy entry.name)

structure Target where
  entry : Member
  start : Nat
  name : String
  path : Tar.MemberPath
  directory : Bool
  mode : UInt32

structure Plan where
  entries : Array Target
  directories : List Target

private def unixTypeMask := 0o170000
private def unixDirectory := 0o040000
private def unixRegularFile := 0o100000
private def permissionBits := 0o777
private def defaultFileMode := 0o666

/-- Validate every selected name before creating anything. Normalized aliases
share a destination. Only regular files and directories have a write operation. -/
def targets (entries : Array (Member × Nat)) : Except String Plan := do
  let mut result : Array Target := #[]
  for (entry, start) in entries do
    let some name := String.fromUTF8? entry.name | throw "invalid ZIP filename"
    if name.contains ':' || name.endsWith "/." then throw "unsafe ZIP filename"
    let .ok (some path) := Tar.memberPath name | throw "unsafe ZIP filename"
    let directory := name.endsWith '/'
    let mode := entry.unixMode.getD (if directory then permissionBits else defaultFileMode)
    let kind := mode &&& unixTypeMask
    if kind != 0 && kind != (if directory then unixDirectory else unixRegularFile) then
      throw "unsupported ZIP member type"
    if directory && entry.size != 0 then throw "nonempty ZIP directory"
    let permissions := (mode &&& permissionBits).toUInt32
    result := result.push (Target.mk entry start name path directory permissions)
  -- In component order a parent immediately precedes its first descendant.
  -- This also puts explicit directories before any children that need them.
  let ordered := result.toList.mergeSort fun a b => compare a.path.parts b.path.parts != .gt
  for parent in ordered, child in ordered.drop 1 do
    if parent.path.parts == child.path.parts then throw "duplicate ZIP destination"
    if !parent.directory && parent.path.parts.isPrefixOf child.path.parts then
      throw "ZIP file used as a directory"
  return ⟨result, ordered.filter (·.directory)⟩

#guard (parse ["-lqq", "archive", "--", "-p"]).toOption.any fun opts =>
  opts.action == .listing && opts.quiet == 2 && opts.names == ["-p".toUTF8]
#guard (parse ["-pt", "archive"]).toOption.isNone
#guard (parse ["-"]).toOption.isNone
#guard dosTime (33 * 65536 + 13 * 2048 + 45 * 32 + 3) == "01-01-1980 13:45"
#guard printable "a\n\x1bb" == "a??b"
#guard printable "\x1f ~\x7f\x80\x9f\xa0Ā" == "? ~???\xa0Ā"

#guard
  let entry : Member := ⟨"a".toUTF8, 0, 0, 0, 0, 0, 0, some 0o106755⟩
  (targets #[(entry, 0)]).toOption.any (fun p => (p.entries[0]?).any (·.mode == 0o755)) &&
    (targets #[(entry, 0), ({ entry with name := "./a".toUTF8 }, 1)]).toOption.isNone &&
    (targets #[({ entry with unixMode := some 0o120777 }, 0)]).toOption.isNone

#guard
  let file : Member := ⟨"a".toUTF8, 0, 0, 0, 0, 0, 0, none⟩
  let child := { file with name := "a/b".toUTF8 }
  (targets #[(file, 0), (child, 1)]).toOption.isNone &&
    (targets #[(child, 0), (file, 1)]).toOption.isNone &&
    (targets #[(child, 0), ({ file with name := "a/".toUTF8 }, 1)]).toOption.isSome

end Lutils.Unzip
