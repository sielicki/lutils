-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private def arString (bytes : ByteArray) : IO String := do
  let some name := String.fromUTF8? bytes | throw (IO.userError "invalid archive text")
  return name

/-- Read ordinary System V archives and GNU and BSD long member names. -/
def foldAr {α : Type} (bytes : ByteArray) (init : α)
    (visit : α → String → ByteArray → IO α) : IO α := do
  unless bytes.extract 0 8 == "!<arch>\n".toUTF8 do throw (IO.userError "invalid archive")
  let mut table := ByteArray.empty
  let mut pos := 8
  let mut acc := init
  while pos < bytes.size do
    if pos + 60 > bytes.size || bytes.extract (pos + 58) (pos + 60) != "`\n".toUTF8 then
      throw (IO.userError "invalid member header")
    -- The fixed-width field is padded on the right. Leading spaces are data.
    let field := ((← arString (bytes.extract pos (pos + 16))).dropEndWhile (· == ' ')).copy
    let size ← TextApplet.natural (← arString (bytes.extract (pos + 48) (pos + 58))).trimAscii.copy
    let start := pos + 60
    pos := start + size + size % 2
    if pos > bytes.size then throw (IO.userError "truncated member")
    let mut payload := bytes.extract start (start + size)
    if field == "/" || field == "/SYM64/" then continue
    if field == "//" then
      table := payload
      continue
    let mut name := field
    if field.startsWith "/" then
      let offset ← TextApplet.natural (field.drop 1).copy
      if offset >= table.size then throw (IO.userError "bad string table offset")
      let mut stop := offset
      while stop < table.size && table[stop]! != 10 do stop := stop + 1
      if stop == table.size then throw (IO.userError "unterminated member name")
      name ← arString (table.extract offset stop)
    else if field.startsWith "#1/" then
      let len ← TextApplet.natural (field.drop 3).copy
      if len > size then throw (IO.userError "truncated member name")
      name ← arString (ByteArray.mk ((payload.extract 0 len).toList.takeWhile (· != 0)).toArray)
      payload := payload.extract len size
    if name.endsWith "/" then name := (name.dropEnd 1).copy
    if name.isEmpty then throw (IO.userError "empty member name")
    if ["__.SYMDEF", "__.SYMDEF SORTED", "__.SYMDEF_64", "__.SYMDEF_64 SORTED"].contains name then
      continue
    acc ← visit acc name payload
  return acc

def runAr : Applet := TextApplet.run "ar t|p ARCHIVE [FILE]..." fun args => do
  let action :: archive :: names := args | throw (IO.userError "missing operation or archive")
  unless ["t", "p", "-t", "-p"].contains action do throw (IO.userError "expected t or p")
  let missing ← foldAr (← readOperandBytes archive) names fun missing name payload => do
    if !names.isEmpty && !names.contains name then return missing
    if action.endsWith "t" then IO.println name else writeStdout payload
    return missing.filter (· != name)
  if let name :: _ := missing then throw (IO.userError s!"{name}: not found in archive")
  return exitOk

abbrev ArApplet := AppletTag "ar" runAr

end Lutils
