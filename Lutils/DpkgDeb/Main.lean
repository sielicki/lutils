-- SPDX-License-Identifier: Apache-2.0
import Lutils.Ar.Main
import Lutils.Tar.Main

namespace Lutils

private structure DebParts where
  version : Bool := false
  archive : Option ByteArray := none

private def debArchive (bytes : ByteArray) (part : String) : IO ByteArray := do
  let result ← foldAr bytes ({} : DebParts) fun parts name payload => do
    if !parts.version then
      unless name == "debian-binary" && payload == "2.0\n".toUTF8 do
        throw (IO.userError "expected Debian package version 2.0")
      return { version := true }
    let some codec := ([(part, Compression.raw), (part ++ ".gz", .gzip),
        (part ++ ".xz", .xz), (part ++ ".zst", .zstd), (part ++ ".bz2", .bzip2),
        (part ++ ".lzma", .lzma)].lookup name) | return parts
    if parts.archive.isSome then throw (IO.userError s!"duplicate {part} archive")
    return { parts with archive := some (← codec.apply payload false) }
  let some archive := result.archive | throw (IO.userError s!"missing {part} archive")
  return archive

def runDpkgDeb : Applet := TextApplet.run "dpkg-deb -f|--ctrl-tarfile|--fsys-tarfile PACKAGE" fun args => do
  let [action, path] := args | throw (IO.userError "expected operation and package")
  unless ["-f", "--field", "--ctrl-tarfile", "--fsys-tarfile"].contains action do
    throw (IO.userError "unsupported operation")
  let part := if action == "--fsys-tarfile" then "data.tar" else "control.tar"
  let data ← debArchive (← readOperandBytes path) part
  if action == "-f" || action == "--field" then
    readTar { action := 'x', stdout := true, names := ["control"] } data (exactFile := true)
  else
    writeStdout data
  return exitOk

abbrev DpkgDebApplet := AppletTag "dpkg-deb" runDpkgDeb

end Lutils
