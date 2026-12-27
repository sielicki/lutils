-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def pciId (dir : System.FilePath) (key : String) : IO String := do
  let raw ← textAt (dir / key).toString
  let digits := if raw.startsWith "0x" then (raw.drop 2).copy else raw
  return padLeft 4 '0' digits.toLower

private def pciLine (dir : System.FilePath) (slot : String) (machine driver : Bool) : IO String := do
  let classId := padLeft 4 '0' ((← pciId dir "class").dropEnd 2).copy
  let vendor ← pciId dir "vendor"
  let device ← pciId dir "device"
  let mut line := s!"{slot} Class {classId}: {vendor}:{device}"
  if machine then
    let sv ← pciId dir "subsystem_vendor"
    let sd ← pciId dir "subsystem_device"
    line := s!"{slot} \"Class {classId}\" \"{vendor}\" \"{device}\" \"{sv}\" \"{sd}\""
  if driver then
    if let .ok path ← (IO.FS.realPath (dir / "driver")).toBaseIO then
      if let some name := path.fileName then
        line := line ++ (if machine then s!" \"{name}\"" else " " ++ name)
  return line

def runLspci : Applet := linuxApplet "lspci [--sysroot DIR] [-mknv]" fun args => do
  let (root, opts) := match args with
    | "--sysroot" :: dir :: rest => (dir, rest)
    | _ => ("/", args)
  let mut machine := false
  let mut driver := false
  for arg in opts do
    unless arg.startsWith "-" && arg != "-" do usageError
    for flag in arg.toList.tail do
      match flag with
      | 'm' => machine := true
      | 'k' => driver := true
      | 'n' | 'v' => pure ()
      | _ => usageError
  let devices := System.FilePath.mk root / "sys/bus/pci/devices"
  for name in ← entries devices.toString do
    let [_, bus, addr] := name.splitOn ":" | continue
    -- A device may disappear while we walk the directory.
    if let .ok line ← (pciLine (devices / name) (bus ++ ":" ++ addr) machine driver).toBaseIO then
      IO.println line
  return exitOk

abbrev LspciApplet := AppletTag "lspci" runLspci

end Lutils
