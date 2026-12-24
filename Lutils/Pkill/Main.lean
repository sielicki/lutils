/- pkill utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

@[extern "lu_signal_named"] private opaque signalNamed (pid sig : UInt32)
    (name : @& String) : IO Bool

/-- Require an explicit, literal match of the Linux comm name.
Use `--` before an option-like name so a stray flag cannot select a process. -/
def runPkill : Applet := command
    "pkill [-SIGNAL | --signal SIGNAL | --signal=SIGNAL] (-x | --exact) [--] NAME" fun args => do
  let (signal, operands) ← match args with
    | "-x" :: rest | "--exact" :: rest => pure ("TERM", rest)
    | "--signal" :: sig :: "-x" :: rest | "--signal" :: sig :: "--exact" :: rest =>
        pure (sig, rest)
    | opt :: "-x" :: rest | opt :: "--exact" :: rest =>
        if opt.startsWith "--signal=" then
          pure ((opt.drop "--signal=".length).toString, rest)
        else if opt.startsWith "-" then
          pure ((opt.drop 1).toString, rest)
        else invalid "expected -SIGNAL or --signal SIGNAL"
    | _ => invalid "expected an optional signal followed by -x or --exact and a name"
  let name ← match operands with
    | ["--", name] => pure name
    | [] | ["--"] => invalid "missing name"
    | [name] =>
        if name.startsWith "-" && name != "-" then invalid "use -- before an option-like name"
        pure name
    | _ => invalid "expected a single name"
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
