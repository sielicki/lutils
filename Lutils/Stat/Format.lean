-- SPDX-License-Identifier: Apache-2.0
import Lutils.Find.Listing
import Lutils.Shared.PathQuote

namespace Lutils.Stat

inductive Part where
  | literal (text : String)
  | field (code : Char)
  | permissions (alternate zero : Bool) (width : Nat)
  deriving BEq

private def maxFieldWidth : Nat := 1024

/-- Parse once for all operands. Only a real %N requests a link target. -/
def parseFormat (fmt : String) : Except String (Array Part) := do
  let mut parts : Array Part := #[]
  let mut text := ""
  let mut percent := false
  let mut alternate := false
  let mut zero := false
  let mut width := 0
  for c in fmt.toList do
    if !percent then
      if c == '%' then percent := true else text := text.push c
      continue
    if c == '#' && width == 0 then
      alternate := true
      continue
    if c.isDigit then
      if width == 0 && c == '0' then zero := true
      width := width * 10 + (c.toNat - '0'.toNat)
      if width > maxFieldWidth then throw "field width out of range"
      continue
    if !text.isEmpty then
      parts := parts.push (.literal text)
      text := ""
    if c == 'a' then
      parts := parts.push (.permissions alternate zero width)
    else if alternate || zero || width != 0 then
      throw "expected %a for octal mode flags"
    else if c == '%' then text := "%"
    else parts := parts.push (.field c)
    percent := false
    alternate := false
    zero := false
    width := 0
  if percent then throw "incomplete format"
  if !text.isEmpty then parts := parts.push (.literal text)
  return parts

#guard (parseFormat "%%N").toOption == some #[.literal "%N"]
#guard (parseFormat "%%%N").toOption == some #[.literal "%", .field 'N']
#guard (parseFormat "%#03a").toOption == some #[.permissions true true 3]
#guard (parseFormat "%1025a").toOption.isNone

private def octal (bits : Nat) (alternate zero : Bool) (width : Nat) : String :=
  let digits := String.ofList (Nat.toDigits 8 bits)
  let value := if alternate && bits != 0 then "0" ++ digits else digits
  padLeft width (if zero then '0' else ' ') value

private theorem padded_length (width : Nat) (fill : Char) (value : String) :
    (padLeft width fill value).length = max width value.length := by
  unfold padLeft
  split
  · omega
  · rw [String.length_append, String.length_ofList, List.length_replicate]
    omega

/-- A field width is a minimum and never truncates special permission bits. -/
theorem octal_width (bits width : Nat) (alternate zero : Bool) :
    (octal bits alternate zero width).length =
      max width (octal bits alternate zero 0).length := by
  simp [octal, padded_length]

#guard octal 0 true true 3 == "000"
#guard octal 0o640 true false 0 == "0640"
#guard octal 0o4755 false true 3 == "4755"

private def fileType (st : FileStat) : String :=
  match FileStat.typeBits st.mode with
  | FileStat.directoryType => "directory"
  | FileStat.symlinkType => "symbolic link"
  | FileStat.charDeviceType => "character special file"
  | FileStat.blockDeviceType => "block special file"
  | FileStat.fifoType => "fifo"
  | FileStat.socketType => "socket"
  | FileStat.regularType => if st.size == 0 then "regular empty file" else "regular file"
  | _ => "special file"

private def hex (value : Nat) : String := (String.ofList (Nat.toDigits 16 value)).toLower

private def asciiDelete : Char := '\x7f'
private def lastC1Control : Char := '\x9f'

/-- The default shell-escape style leaves ordinary pathnames bare. -/
private def quotePath (path : String) (unicode : Bool) : String :=
  let special := path.isEmpty || path.startsWith "#" || path.startsWith "~" ||
    path == "{" || path == "}" || path.toList.any fun c =>
      c <= ' ' || (c >= asciiDelete && (!unicode || c <= lastC1Control)) ||
        "!\"$&'()*;<=>?[\\^`|".contains c
  if special then shellQuotePath path unicode else path

private def quotedName (name : String) (target : Option String) (unicode : Bool) : String :=
  let quoted := quotePath name unicode
  match target with
  | none => quoted
  | some link => quoted ++ " -> " ++ quotePath link unicode

#guard quotedName "d/link" (some "../target") false == "d/link -> ../target"
#guard quotedName "a link" (some "target") false == "'a link' -> target"
#guard quotedName "$HOME" none false == "'$HOME'"

def render (parts : Array Part) (name : String) (snapshot : FileStat.Snapshot)
    (target : Option String) (unicode : Bool) : Except String String := do
  let st := snapshot.info
  let mut out := ""
  for part in parts do
    let text ← match part with
      | .literal s => pure s
      | .permissions alt zero width => pure (octal st.permissions alt zero width)
      | .field c => match c with
        | 'A' => pure (Find.modeText st.mode)
        | 'b' => pure (toString st.blocks)
        | 'B' => pure (toString FileStat.bytesPerBlock)
        | 'd' => pure (toString st.device)
        | 'D' => pure (hex st.device)
        | 'f' => pure (hex st.mode)
        | 'F' => pure (fileType st)
        | 'g' => pure (toString st.gid)
        | 'h' => pure (toString st.links)
        | 'i' => pure (toString st.inode)
        | 'n' => pure name
        | 'N' => pure (quotedName name target unicode)
        | 's' => pure (toString st.size)
        | 't' | 'T' => do
          let some (major, minor) := st.rdev | throw "device numbers unavailable"
          pure (hex (if c == 't' then major else minor))
        | 'u' => pure (toString st.uid)
        | 'x' => pure (Calendar.fileTime ⟨snapshot.access, snapshot.accessNs.toUInt32⟩)
        | 'y' => pure (Calendar.fileTime ⟨st.modified, snapshot.modifiedNs.toUInt32⟩)
        | 'X' => pure (toString snapshot.access)
        | 'Y' => pure (toString st.modified)
        | _ => throw s!"unsupported format %{c}"
    out := out ++ text
  return out

#guard
  let st : FileStat := ⟨15, 77, 0o120777, 1, 12, 30, 6, 0, 0, none⟩
  let fmt := parseFormat "%n: %N %a %A %i %D %%N"
  (fmt.bind fun parts => render parts "link" ⟨st, 0, 0, 0⟩ (some "a file") false).toOption ==
    some "link: link -> 'a file' 777 lrwxrwxrwx 77 f %N"

end Lutils.Stat
