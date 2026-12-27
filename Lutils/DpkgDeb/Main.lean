-- SPDX-License-Identifier: Apache-2.0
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

private def readArchive (bytes : ByteArray) (part : String) : IO ByteArray := do
  let result ← Ar.foldMembers bytes ({} : Parts) fun parts name payload => do
    let some codec ← IO.ofExcept (select part parts name payload)
      | return { parts with version := true }
    return { parts with archive := some (← codec.apply payload false) }
  let some archive := result.archive | throw (IO.userError s!"missing {part} archive")
  return archive

end DpkgDeb

def runDpkgDeb : Applet := TextApplet.run "dpkg-deb -f|--ctrl-tarfile|--fsys-tarfile PACKAGE" fun args => do
  let (action, path) ← IO.ofExcept (DpkgDeb.parse args)
  let part := if action = .data then "data.tar" else "control.tar"
  let data ← DpkgDeb.readArchive (← readOperandBytes path) part
  match action with
  | .field => Tar.printFile data "control"
  | .control | .data => writeStdout data
  return exitOk

abbrev DpkgDebApplet := AppletTag "dpkg-deb" runDpkgDeb

end Lutils
