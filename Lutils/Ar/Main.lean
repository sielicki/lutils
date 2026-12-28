-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils
namespace Ar

private def text (bytes : ByteArray) : Except String String := do
  let some s := String.fromUTF8? bytes | throw "invalid archive text"
  return s

private def firstOffset (bytes : ByteArray) : Except String Nat :=
  let magic := "!<arch>\n".toUTF8
  if bytes.extract 0 magic.size == magic then .ok magic.size else .error "invalid archive"

-- Byte offsets are relative to the beginning of each member header.
private def nameFieldWidth : Nat := 16
private def sizeFieldOffset : Nat := 48
private def trailerOffset : Nat := 58
private def headerSize : Nat := 60
private def memberAlignment : Nat := 2

/-- A 60-byte header precedes each payload. Odd lengths require a padding byte. -/
def nextOffset (pos size : Nat) : Nat := pos + headerSize + size + size % memberAlignment

structure Frame (bytes : ByteArray) (pos : Nat) where
  field : String
  size : Nat
  fits : nextOffset pos size ≤ bytes.size

def Frame.payload {bytes : ByteArray} {pos : Nat} (frame : Frame bytes pos) : ByteArray :=
  bytes.extract (pos + headerSize) (pos + headerSize + frame.size)

/-- The cursor advances even for empty members, preserves alignment and skips
padding without exposing it to the name decoder or the output stream. -/
theorem Frame.bounds {bytes : ByteArray} {pos : Nat} (frame : Frame bytes pos) :
    pos < nextOffset pos frame.size ∧ nextOffset pos frame.size % 2 = pos % 2 ∧
      frame.payload.size = frame.size := by
  have fits := frame.fits
  rw [Frame.payload, ByteArray.size_extract]
  unfold nextOffset headerSize memberAlignment at fits ⊢
  omega

def parseFrame (bytes : ByteArray) (pos : Nat) : Except String (Frame bytes pos) := do
  let headerEnd := pos + headerSize
  let trailer := pos + trailerOffset
  if headerEnd > bytes.size || bytes.extract trailer headerEnd != "`\n".toUTF8 then
    throw "invalid member header"
  -- The fixed-width field is padded on the right. Leading spaces are data.
  let field := ((← text (bytes.extract pos (pos + nameFieldWidth))).dropEndWhile (· == ' ')).copy
  let sizeField ← text (bytes.extract (pos + sizeFieldOffset) trailer)
  let size ← TextApplet.parseNatural sizeField.trimAscii.copy
  if fits : nextOffset pos size ≤ bytes.size then return ⟨field, size, fits⟩
  else throw "truncated member"

private def tableName (table : ByteArray) (offset : Nat) : Except String String := do
  let terminator : UInt8 := '\n'.toNat.toUInt8
  if offset >= table.size then throw "bad string table offset"
  for h : stop in [offset:table.size] do
    if table[stop] == terminator then return ← text (table.extract offset stop)
  throw "unterminated member name"

/-- Decode System V, GNU and BSD names, returning the current string table
and an optional file. Symbol indexes and the table itself produce no file. -/
def Frame.decode {bytes : ByteArray} {pos : Nat} (frame : Frame bytes pos) (table : ByteArray) :
    Except String (ByteArray × Option (String × ByteArray)) := do
  let field := frame.field
  if field == "/" || field == "/SYM64/" then return (table, none)
  if field == "//" then return (frame.payload, none)
  let mut name := field
  let mut payload := frame.payload
  if let some offset := field.dropPrefix? "/" then
    name ← tableName table (← TextApplet.parseNatural offset.copy)
  else if let some length := field.dropPrefix? "#1/" then
    let len ← TextApplet.parseNatural length.copy
    if len > frame.size then throw "truncated member name"
    let nul : UInt8 := 0
    name ← text (ByteArray.mk ((payload.extract 0 len).toList.takeWhile (· != nul)).toArray)
    payload := payload.extract len frame.size
  if let some stem := name.dropSuffix? "/" then name := stem.copy
  if name.isEmpty then throw "empty member name"
  if ["__.SYMDEF", "__.SYMDEF SORTED", "__.SYMDEF_64", "__.SYMDEF_64 SORTED"].contains name then
    return (table, none)
  return (table, some (name, payload))

private def oddMember :=
  ("#1/2" ++ TextApplet.spaces 44 ++ "3" ++ TextApplet.spaces 9 ++ "`\nxyZ").toUTF8

#guard (firstOffset "!<arch>\n".toUTF8).toOption == some 8
#guard (firstOffset "!<arch>".toUTF8).toOption.isNone
#guard match parseFrame oddMember 0 with
  | .error msg => msg == "truncated member"
  | _ => false
#guard ((parseFrame (oddMember.push 10) 0).bind (·.decode ByteArray.empty)).toOption ==
  some (ByteArray.empty, some ("xy", "Z".toUTF8))
#guard (tableName "a/\nlong/\n".toUTF8 3).toOption == some "long/"
#guard (tableName "name".toUTF8 0).toOption.isNone

/-- Visit each file before parsing the next header. The caller chooses how
archive errors enter the same monad as the visitor. -/
def foldMembers {α ε : Type} [Monad m] [MonadExceptOf ε m] (error : String → ε)
    (bytes : ByteArray) (init : α) (visit : α → String → ByteArray → m α) : m α := do
  go (← liftExcept ((firstOffset bytes).mapError error)) ByteArray.empty init
where
  go (pos : Nat) (table : ByteArray) (acc : α) : m α :=
    if _more : pos < bytes.size then do
      let frame ← liftExcept ((parseFrame bytes pos).mapError error)
      let (table, file) ← liftExcept ((frame.decode table).mapError error)
      let acc ← match file with
        | some (name, payload) => visit acc name payload
        | none => pure acc
      go (nextOffset pos frame.size) table acc
    else pure acc
  termination_by bytes.size - pos
  decreasing_by
    have := (Frame.bounds frame).1
    omega

#guard (foldMembers (m := Except String) id ("!<arch>\n".toUTF8 ++ oddMember.push 10) []
  (fun files name payload => pure ((name, payload) :: files))).toOption == some [("xy", "Z".toUTF8)]

end Ar

def runAr : Applet := TextApplet.run "ar t|p ARCHIVE [FILE]..." fun args => do
  let action :: archive :: names := args | throw (IO.userError "missing operation or archive")
  unless ["t", "p", "-t", "-p"].contains action do throw (IO.userError "expected t or p")
  let bytes ← readOperandBytes archive
  let missing ← Ar.foldMembers (m := IO) IO.userError bytes names fun missing name payload => do
    if !names.isEmpty && !names.contains name then return missing
    if action.endsWith "t" then IO.println name else writeStdout payload
    return missing.filter (· != name)
  if let name :: _ := missing then throw (IO.userError s!"{name}: not found in archive")
  return exitOk

abbrev ArApplet := AppletTag "ar" runAr

end Lutils
