-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

open Linux

private def booleanDirectory (root : System.FilePath) : IO System.FilePath := do
  for path in [root / "sys/fs/selinux/booleans", root / "selinux/booleans"] do
    if ← path.isDir then return path
  throw (IO.userError "SELinux is disabled")

private def booleanState : String → IO String
  | "0" => pure "off"
  | "1" => pure "on"
  | _ => throw (IO.userError "invalid SELinux boolean value")

def runGetsebool : Applet :=
  TextApplet.run "getsebool [--sysroot DIR] (-a | NAME...)" fun args => do
    let opts ← TextApplet.parse args ["-a"] ["--sysroot"]
    if opts.has "-a" != opts.operands.isEmpty then usageError
    for name in opts.operands do
      if name.isEmpty || name == "." || name == ".." || name.contains '/' then usageError
    let dir ← booleanDirectory (System.FilePath.mk (opts.get "--sysroot" "/"))
    let names ← if opts.has "-a" then entries dir.toString else pure opts.operands
    if names.isEmpty then IO.println "No booleans"
    for name in names do
      let state ← textAt (dir / name).toString
      let [current, pendingBit] := state.splitOn " "
        | throw (IO.userError s!"invalid boolean state for {name}")
      let active ← booleanState current
      let pending ← booleanState pendingBit
      let extra := if active == pending then "" else s!" pending: {pending}"
      IO.println s!"{name} --> {active}{extra}"
    return exitOk

abbrev GetseboolApplet := AppletTag "getsebool" runGetsebool

end Lutils
