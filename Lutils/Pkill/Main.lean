/- pkill utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

@[extern "lu_signal_named"] private opaque signalNamed (pid sig : UInt32)
    (name : @& String) : IO Bool

/-- pkill [-SIGNAL | --signal SIGNAL | --signal=SIGNAL] (-x | --exact) NAME.
Require an explicit, literal match of the Linux comm name. -/
def runPkill : Applet := command
    "pkill [-SIGNAL | --signal SIGNAL | --signal=SIGNAL] (-x | --exact) NAME" fun args => do
  let (signal, exactFlag, name) ← match args with
    | [flag, name] => pure ("TERM", flag, name)
    | ["--signal", sig, flag, name] => pure (sig, flag, name)
    | [opt, flag, name] =>
        if opt.startsWith "--signal=" then
          pure ((opt.drop "--signal=".length).toString, flag, name)
        else if opt.startsWith "-" then
          pure ((opt.drop 1).toString, flag, name)
        else invalid "expected -SIGNAL or --signal SIGNAL"
    | _ => invalid "expected an optional signal followed by -x or --exact and a name"
  unless exactFlag == "-x" || exactFlag == "--exact" do invalid "expected -x or --exact"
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
