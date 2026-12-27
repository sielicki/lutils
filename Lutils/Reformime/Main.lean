-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.BaseEncoding
import Lutils.Shared.TextApplet

namespace Lutils

private def mimeHeader (headers : List String) (key : String) : String := Id.run do
  for line in headers do
    if line.toLower.startsWith (key ++ ":") then
      return (line.drop (key.length + 1)).trimAscii.copy
  return ""

private def mimeParameter (field key : String) : IO String := do
  for piece in (field.splitOn ";").drop 1 do
    let name :: rest := piece.splitOn "=" | continue
    if name.trimAscii.copy.toLower != key then continue
    let raw := ("=".intercalate rest).trimAscii.copy
    let value := if raw.startsWith "\"" && raw.endsWith "\"" then
        ((raw.drop 1).dropEnd 1).copy else raw
    if value.isEmpty || value.contains '"' || value.contains '\\' ||
        value.toList.any (fun c => c.toNat < 32 || c.toNat == 127) then
      throw (IO.userError s!"invalid {key}")
    return value
  throw (IO.userError s!"missing {key}")

private def mimePart (lines : List String) : IO (String × ByteArray) := do
  let (headers, body) := lines.span (fun line => !line.isEmpty)
  if body.isEmpty then throw (IO.userError "missing body")
  let name ← mimeParameter (mimeHeader headers "content-disposition") "filename"
  if name == "." || name == ".." || name.contains '/' then
    throw (IO.userError "expected a plain filename")
  let encoding := (mimeHeader headers "content-transfer-encoding").toLower
  if encoding.isEmpty || encoding == "7bit" then
    let bytes := ("\n".intercalate (body.drop 1)).toUTF8
    if bytes.toList.any (· >= 128) then throw (IO.userError "invalid 7bit body")
    return (name, bytes)
  unless encoding == "base64" do throw (IO.userError "unsupported transfer encoding")
  let encoded := ("".intercalate body).toUTF8
  let mut padded := false
  for byte in encoded do
    if byte == 61 then padded := true
    else if padded then throw (IO.userError "data after base64 padding")
  let decoded := BaseEncoding.decode .base64 false encoded
  unless decoded.valid do throw (IO.userError "invalid base64")
  return (name, decoded.bytes)

private def mimeParts (text : String) : IO (Array (String × ByteArray)) := do
  let lines := (text.replace "\r\n" "\n").splitOn "\n"
  let (headers, body) := lines.span (fun line => !line.isEmpty)
  let content := mimeHeader headers "content-type"
  if !content.toLower.startsWith "multipart/" then return #[← mimePart lines]
  unless ((content.splitOn ";").headD "").trimAscii.copy.toLower == "multipart/mixed" do
    throw (IO.userError "expected multipart/mixed")
  let marker := "--" ++ (← mimeParameter content "boundary")
  let mut parts := #[]
  let mut started := false
  let mut part : List String := []
  for line in body do
    if line == marker || line == marker ++ "--" then
      -- Preserve the line ending immediately before the boundary for plain text.
      if started then parts := parts.push (← mimePart ("" :: part).reverse)
      if line != marker then
        if parts.isEmpty then throw (IO.userError "no attachments")
        return parts
      started := true
      part := []
    else if started then part := line :: part
  throw (IO.userError "missing final MIME boundary")

def runReformime : Applet := TextApplet.run "reformime -x PREFIX" fun args => do
  let ["-x", output] := args | throw (IO.userError "expected -x PREFIX")
  let some message := String.fromUTF8? (← readStdinBytes) | throw (IO.userError "invalid message")
  let parts ← mimeParts message
  for (name, data) in parts do
    let file ← IO.FS.Handle.mk (output ++ name) .writeNew
    file.write data
    file.flush
  return exitOk

abbrev ReformimeApplet := AppletTag "reformime" runReformime

end Lutils
