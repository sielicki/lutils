-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxCpu

namespace Lutils

open Linux

/-- Only write an existing, offline CPU control. Never create a missing control. -/
private def enableCpu (base : String) (id : Nat) (online : List Nat) : IO Unit := do
  if online.contains id then
    IO.println s!"CPU {id} is already enabled"
    return
  let path : System.FilePath := s!"{base}/cpu{id}/online"
  let info ← path.symlinkMetadata
  unless info.type == .file do usageError
  unless (← textAt path.toString) == "0" do
    throw (IO.userError s!"invalid online control for CPU {id}")
  let handle ← IO.FS.Handle.mk path .readWrite
  handle.putStr "1\n"
  handle.flush
  IO.println s!"CPU {id} enabled"

private def splitAttached (flag : String) (args : List String) : List String :=
  match args with
  | arg :: rest =>
      if arg.startsWith (flag ++ "=") then
        flag :: (arg.drop (flag.length + 1)).copy :: rest
      else args
  | [] => []

/-- List CPUs by default or enable one CPU. Put the optional sysroot first.
    Both long options with values accept a space or an equals sign. -/
def runChcpu : Applet := linuxApplet
    "chcpu [-s DIR | --sysroot DIR | --sysroot=DIR] [--list | -e CPU | --enable CPU | --enable=CPU]" fun args => do
  let (root, opts) := match splitAttached "--sysroot" args with
    | "--sysroot" :: dir :: rest | "-s" :: dir :: rest => (dir, rest)
    | _ => ("/", args)
  if root.isEmpty then usageError
  let target : Option Nat ← match splitAttached "--enable" opts with
    | [] | ["--list"] => pure none
    | ["--enable", arg] | ["-e", arg] => do
        let some id := arg.toNat? | throw (IO.userError s!"failed to parse CPU list: {arg}")
        pure (some id)
    | _ => usageError
  let base := ((root : System.FilePath) / "sys/devices/system/cpu").toString
  let online ← cpuIds (← textAt (base ++ "/online"))
  let present ← cpuIds (← textAt (base ++ "/present"))
  match target with
  | none =>
      IO.println "CPU STATE"
      for id in present do
        let state := if online.contains id then "online" else "offline"
        IO.println s!"{id} {state}"
  | some id =>
      unless present.contains id do throw (IO.userError s!"CPU {id} is not present")
      enableCpu base id online
  return exitOk

abbrev ChcpuApplet := AppletTag "chcpu" runChcpu

end Lutils
