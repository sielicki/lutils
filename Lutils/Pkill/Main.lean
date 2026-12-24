/- pkill utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

@[extern "lu_signal_named"] private opaque signalNamed (pid sig : UInt32)
    (name : @& String) : IO Bool

/-- Exact comm names only. Require -x to make the selection explicit. -/
def runPkill : Applet := command "pkill [-SIGNAL] -x NAME" fun args => do
  let (signal, name) ← match args with
    | ["-x", name] => pure ("TERM", name)
    | [flag, "-x", name] =>
        if !flag.startsWith "-" then invalid "expected -SIGNAL"
        pure ((flag.drop 1).toString, name)
    | _ => invalid "expected [-SIGNAL] -x NAME"
  if name.isEmpty then invalid "empty name"
  let sig ← signalNumber signal
  let self ← IO.Process.getPID
  let mut count := 0
  for entry in ← System.FilePath.readDir "/proc" do
    let some pid := entry.fileName.toNat? | continue
    if pid == self.toNat || pid <= 1 then continue
    if ← signalNamed pid.toUInt32 sig name then count := count + 1
  if count == 0 then invalid "no matching processes"

/-- Multicall registration for `pkill`. -/
abbrev PkillApplet := AppletTag "pkill" runPkill

end Lutils
