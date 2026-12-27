-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

open Linux

private def loopNumber? (name : String) : Option Nat := do
  guard (name.startsWith "loop")
  let n ← (name.drop 4).copy.toNat?
  guard (name == s!"loop{n}")
  return n

private def showLoopDevice (base : System.FilePath) (n : Nat) (all : Bool) : IO Unit := do
  let dir := base / s!"loop{n}" / "loop"
  try
    let raw ← IO.FS.readFile (dir / "backing_file")
    let path := if raw.endsWith "\n" then (raw.dropEnd 1).copy else raw
    let offset ← number (← textAt (dir / "offset").toString)
    IO.println s!"/dev/loop{n}: {offset} {path}"
  catch e =>
    -- A device without a backing file has no loop directory.
    if let .noFileOrDirectory .. := e then
      if all then return
    throw e

def runLosetup : Applet :=
  TextApplet.run "losetup [--sysroot DIR] (-a | /dev/loopN)" fun args => do
    let opts ← TextApplet.parse args ["-a"] ["--sysroot"]
    let base := System.FilePath.mk (opts.get "--sysroot" "/") / "sys/block"
    match opts.has "-a", opts.operands with
    | true, [] =>
      let devices := (← entries base.toString).filterMap loopNumber?
      for n in devices.mergeSort do showLoopDevice base n true
    | false, [path] =>
      unless path.startsWith "/dev/" do usageError
      let some n := loopNumber? (path.drop 5).copy | usageError
      showLoopDevice base n false
    | _, _ => usageError
    return exitOk

abbrev LosetupApplet := AppletTag "losetup" runLosetup

end Lutils
