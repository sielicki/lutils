-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Ar.Main
import Lutils.Tar.Main

namespace Lutils
namespace DpkgDeb

inductive Action where
  | field | control | data
  deriving DecidableEq

def parse (args : List String) : Except String (Action × String) :=
  match args with
  | ["-f", path] | ["--field", path] => .ok (.field, path)
  | ["--ctrl-tarfile", path] => .ok (.control, path)
  | ["--fsys-tarfile", path] => .ok (.data, path)
  | [_, _] => .error "unsupported operation"
  | _ => .error "expected operation and package"

private structure Parts where
  version : Bool := false
  archive : Option ByteArray := none

private def codec? (part name : String) : Option Compression :=
  [(part, Compression.raw), (part ++ ".gz", .gzip), (part ++ ".xz", .xz),
   (part ++ ".zst", .zstd), (part ++ ".bz2", .bzip2), (part ++ ".lzma", .lzma)].lookup name

private def select (part : String) (parts : Parts) (name : String) (payload : ByteArray) :
    Except String (Option Compression) :=
  if parts.version then
    match codec? part name with
    | none => .ok none
    | some codec =>
      if parts.archive.isSome then .error s!"duplicate {part} archive" else .ok (some codec)
  else if name == "debian-binary" && payload == "2.0\n".toUTF8 then .ok none
  else .error "expected Debian package version 2.0"

/-- Only a first matching archive after the version marker can invoke a decoder. -/
private theorem select_codec (part : String) (parts : Parts) (name : String)
    (payload : ByteArray) (codec : Compression) :
    select part parts name payload = .ok (some codec) ↔
      parts.version = true ∧ parts.archive = none ∧ codec? part name = some codec := by
  unfold select
  split
  · cases parts.archive <;> cases codec? part name <;> simp_all
  · split <;> simp_all

#guard parse ["--field", "-"] = .ok (.field, "-")
#guard parse ["-f", "pkg", "extra"] = .error "expected operation and package"
#guard codec? "control.tar" "control.tar.gz" == some .gzip
#guard codec? "control.tar" "control.tar.gz.bak" == none
#guard codec? "control.tar" "data.tar" == none

private def visit (part : String) (parts : Parts) (name : String) (payload : ByteArray) :
    Except String Parts := do
  let some codec ← select part parts name payload | return { parts with version := true }
  return { parts with archive := some (← codec.transform payload false) }

/-- Once an archive has been decoded, later members either leave it intact
or report a duplicate, even if they use a different compression format. -/
private theorem visit_selected (part name : String) (archive payload : ByteArray) :
    visit part ⟨true, some archive⟩ name payload =
      if (codec? part name).isSome then .error s!"duplicate {part} archive"
      else .ok ⟨true, some archive⟩ := by
  unfold visit select
  cases codec? part name <;> rfl

private def readArchive (bytes : ByteArray) (part : String) : Except String ByteArray := do
  let result ← Ar.foldMembers (m := Except String) id bytes ({} : Parts) (visit part)
  let some archive := result.archive | throw s!"missing {part} archive"
  return archive

-- Four-byte members keep the fixtures independent of tar and compression encoders.
private def member4 (name data : String) : ByteArray :=
  (name ++ TextApplet.spaces (48 - name.length) ++ "4         `\n" ++ data).toUTF8

private def lead := "!<arch>\n".toUTF8 ++ member4 "debian-binary" "2.0\n"

#guard readArchive (lead ++ member4 "data.tar" "data" ++ member4 "control.tar" "ctrl")
  "control.tar" = .ok "ctrl".toUTF8
#guard readArchive (lead ++ member4 "control.tar.gz" "oops" ++ "x".toUTF8) "control.tar" =
  .error "cannot decompress archive"
#guard readArchive (lead ++ member4 "control.tar" "ctrl" ++ "x".toUTF8) "control.tar" =
  .error "invalid member header"
#guard readArchive (lead ++ member4 "control.tar" "ctrl" ++ member4 "control.tar.gz" "oops")
  "control.tar" = .error "duplicate control.tar archive"

end DpkgDeb

def runDpkgDeb : Applet := TextApplet.run "dpkg-deb -f|--ctrl-tarfile|--fsys-tarfile PACKAGE" fun args => do
  let (action, path) ← IO.ofExcept (DpkgDeb.parse args)
  let part := if action = .data then "data.tar" else "control.tar"
  let data ← IO.ofExcept (DpkgDeb.readArchive (← readOperandBytes path) part)
  match action with
  | .field => Tar.printFile data "control"
  | .control | .data => writeStdout data
  return exitOk

abbrev DpkgDebApplet := AppletTag "dpkg-deb" runDpkgDeb

end Lutils
