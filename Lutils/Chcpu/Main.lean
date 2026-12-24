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

def runChcpu : Applet := linuxApplet "chcpu [--sysroot DIR] [--list | -e CPU | --enable CPU]" fun args => do
  let (root, opts) := match args with
    | "--sysroot" :: dir :: rest | "-s" :: dir :: rest => (dir, rest)
    | _ => ("/", args)
  if root.isEmpty then usageError
  let base := ((root : System.FilePath) / "sys/devices/system/cpu").toString
  let online ← cpuIds (← textAt (base ++ "/online"))
  let present ← cpuIds (← textAt (base ++ "/present"))
  match opts with
  | [] | ["--list"] =>
      IO.println "CPU STATE"
      for id in present do
        let state := if online.contains id then "online" else "offline"
        IO.println s!"{id} {state}"
  | ["--enable", arg] | ["-e", arg] =>
      let id ← number arg
      unless present.contains id do throw (IO.userError s!"CPU {id} is not present")
      enableCpu base id online
  | _ => usageError
  return exitOk

abbrev ChcpuApplet := AppletTag "chcpu" runChcpu

end Lutils
