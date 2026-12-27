-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.BaseEncoding
import Lutils.Shared.ProofGuard
import Lutils.Shared.TextApplet

namespace Lutils
namespace Reformime

private def header (headers : List String) (key : String) : String := Id.run do
  for line in headers do
    if line.toLower.startsWith (key ++ ":") then
      return (line.drop (key.length + 1)).trimAscii.copy
  return ""

-- A semicolon in a quoted value cannot introduce another parameter.
private def parameters (field : String) : Except String (List String) := do
  let mut pieces := []
  let mut piece := ""
  let mut quoted := false
  for c in field.toList do
    if c == '\\' then throw "unsupported parameter escape"
    if c == '"' then quoted := !quoted
    if c == ';' && !quoted then
      pieces := piece :: pieces
      piece := ""
    else piece := piece.push c
  if quoted then throw "unterminated MIME parameter"
  return (piece :: pieces).reverse.drop 1

def validParameter (value : String) : Bool :=
  value != "" && value.toList.all fun c =>
    32 ≤ c.toNat && c.toNat != 127 && c != '\\' && c != '"'

private def parameter (field key : String) : Except String {s : String // validParameter s} := do
  for piece in ← parameters field do
    let name :: rest := piece.splitOn "=" | continue
    if name.trimAscii.copy.toLower != key then continue
    let raw := ("=".intercalate rest).trimAscii.copy
    let value := if raw.startsWith "\"" && raw.endsWith "\"" then
        ((raw.drop 1).dropEnd 1).copy else raw
    if valid : validParameter value then return ⟨value, valid⟩
    throw s!"invalid {key}"
  throw s!"missing {key}"

structure Part where
  name : String
  data : ByteArray
  valid : validParameter name
  plain : name != "." && name != ".." && !name.contains '/'

/-- Every name reaching the writer is a single nonempty component, including
when the OS interprets a NUL as the end of a path. -/
theorem Part.plainName (part : Part) :
    part.name ≠ "" ∧ part.name ≠ "." ∧ part.name ≠ ".." ∧ part.name.contains '/' = false ∧
      '\\' ∉ part.name.toList ∧ '\x00' ∉ part.name.toList := by
  have valid := part.valid
  rw [validParameter, Bool.and_eq_true, List.all_eq_true] at valid
  have plain : part.name ≠ "." ∧ part.name ≠ ".." ∧ part.name.contains '/' = false := by
    simpa [and_assoc] using part.plain
  exact ⟨by simpa using valid.1, plain.1, plain.2.1, plain.2.2,
    mt (valid.2 '\\') (by decide), mt (valid.2 '\x00') (by decide)⟩

#guard_proofs Part.plainName

private def stripCR (line : String) : String :=
  if line.endsWith "\r" then (line.dropEnd 1).copy else line

private def decodeBody (encoding : String) (body : List String) (beforeBoundary : Bool) :
    Except String ByteArray := do
  if encoding.isEmpty || encoding == "7bit" then
    -- Splitting on LF leaves CR intact. Restore the LF before a boundary
    -- only when a body line actually preceded it.
    let text := "\n".intercalate body
    let bytes := (if beforeBoundary && !body.isEmpty then text.push '\n' else text).toUTF8
    if bytes.data.any (· >= 128) then throw "invalid 7bit body"
    return bytes
  unless encoding == "base64" do throw "unsupported transfer encoding"
  let encoded := ("".intercalate (body.map stripCR)).toUTF8
  let mut padded := false
  for byte in encoded do
    if byte == 61 then padded := true
    else if padded then throw "data after base64 padding"
  let decoded := BaseEncoding.decode .base64 false encoded
  unless decoded.valid do throw "invalid base64"
  return decoded.bytes

-- This subset accepts one field per line. A missing blank line must not let
-- a boundary or payload disappear into the header block.
private def splitHeaders (lines : List String) : Except String (List String × List String) := do
  let (headers, rest) := lines.span fun line => line != "" && line != "\r"
  let _ :: body := rest | throw "missing body"
  for line in headers do
    let name :: _ :: _ := line.splitOn ":" | throw "invalid MIME header"
    if name.isEmpty || name.toList.any (fun c => c.toNat < 33 || c.toNat > 126) then
      throw "invalid MIME header"
  return (headers, body)

private def parsePart (headers body : List String) (beforeBoundary : Bool) : Except String Part := do
  let ⟨name, valid⟩ ← parameter (header headers "content-disposition") "filename"
  if plain : name != "." && name != ".." && !name.contains '/' then
    let encoding := (header headers "content-transfer-encoding").toLower
    return ⟨name, ← decodeBody encoding body beforeBoundary, valid, plain⟩
  throw "expected a plain filename"

def parse (text : String) : Except String (Array Part) := do
  let (headers, body) ← splitHeaders (text.splitOn "\n")
  if body.isEmpty then throw "missing body"
  let content := header headers "content-type"
  if !content.toLower.startsWith "multipart/" then return #[← parsePart headers body false]
  unless ((content.splitOn ";").headD "").trimAscii.copy.toLower == "multipart/mixed" do
    throw "expected multipart/mixed"
  let marker := "--" ++ (← parameter content "boundary").val
  let isBoundary := fun line => line == marker || line == marker ++ "--"
  -- A quoted boundary may itself contain a colon and look like a field.
  if headers.any (fun line => isBoundary (stripCR line)) then throw "missing header separator"
  let mut parts := #[]
  let mut started := false
  let mut part : List String := []
  for raw in body do
    let line := stripCR raw
    if isBoundary line then
      if started then
        let (fields, payload) ← splitHeaders part.reverse
        parts := parts.push (← parsePart fields payload true)
      if line != marker then
        if parts.isEmpty then throw "no attachments"
        return parts
      started := true
      part := []
    else if started then part := raw :: part
  throw "missing final MIME boundary"

#guard ((parameter "inline; name=\"x; filename=wrong; y\"; filename=right" "filename").toOption.map
  Subtype.val) == some "right"
#guard (parameter "inline; name=\"x; filename=wrong" "filename").toOption.isNone
#guard (parse "Content-Disposition: inline; filename=\"../outside\"\n\nx").toOption.isNone
#guard (parse "Content-Disposition: inline; filename=\"bad\x00name\"\n\nx").toOption.isNone
#guard (parse "Content-Disposition: inline; filename=note\r\n\r\na\r\nb").toOption.map
  (fun parts => parts.map (·.data)) == some #["a\r\nb".toUTF8]
#guard (splitHeaders ["Content-Disposition: inline; filename=note"]).toOption.isNone
#guard (parse "Content-Disposition: inline; filename=note\n").toOption.isNone
#guard (parse "Content-Disposition: inline; filename=note\ndropped\n\nremaining").toOption.isNone
#guard (parse ("Content-Type: multipart/mixed; boundary=\"a:b\"\n" ++
  "--a:b\nContent-Disposition: inline; filename=first\n\nx\n" ++
  "--a:b\nContent-Disposition: inline; filename=second\n\ny\n--a:b--\n")).toOption.isNone
#guard (decodeBody "base64" ["YQ==", "Yg=="] false).toOption.isNone

end Reformime

def runReformime : Applet := TextApplet.run "reformime -x PREFIX" fun args => do
  let ["-x", output] := args | throw (IO.userError "expected -x PREFIX")
  let some message := String.fromUTF8? (← readStdinBytes) | throw (IO.userError "invalid message")
  let parts ← IO.ofExcept (Reformime.parse message)
  for part in parts do
    let file ← IO.FS.Handle.mk (output ++ part.name) .writeNew
    file.write part.data
    file.flush
  return exitOk

abbrev ReformimeApplet := AppletTag "reformime" runReformime

end Lutils
