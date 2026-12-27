-- SPDX-License-Identifier: Apache-2.0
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
  let (signal, selectors) := match args with
    | "--signal" :: sig :: rest => (sig, rest)
    | opt :: rest =>
        if opt.startsWith "--signal=" then
          ((opt.drop "--signal=".length).toString, rest)
        else if opt.startsWith "-" && !["-x", "--exact", "--"].contains opt then
          ((opt.drop 1).toString, rest)
        else ("TERM", args)
    | [] => ("TERM", [])
  let sig ← signalNumber signal
  let (exactName, operands) := match selectors with
    | "-x" :: rest | "--exact" :: rest => (true, rest)
    | _ => (false, selectors)
  let name ← match operands with
    | ["--", name] => pure name
    | [] | ["--"] => invalid "missing name"
    | [name] =>
        if name.startsWith "-" && name != "-" then invalid "use -- before an option-like name"
        pure name
    | _ => invalid "expected a single name"
  if name.isEmpty then invalid "empty name"
  -- A plain literal longer than Linux's comm limit can be rejected without a lookup.
  if name.utf8ByteSize > 15 && !name.toList.any (fun c => ".^$*+?()[]{}|\\".toList.contains c) then
    invalid ("pattern that searches for process name longer than 15 characters " ++
      "will result in zero matches\nTry `pkill -f' option to match against the complete command line.")
  unless exactName do invalid "expected an optional signal followed by -x or --exact and a name"
  let self ← IO.Process.getPID
  let mut count := 0
  for entry in ← System.FilePath.readDir "/proc" do
    let some pid := entry.fileName.toNat? | continue
    if pid == self.toNat || pid <= 1 then continue
    if ← signalNamed pid.toUInt32 sig name then count := count + 1
  if count == 0 then invalid "no matching processes"

/-- Standalone entry point for `pkill`. -/
abbrev PkillApplet := AppletTag "pkill" runPkill

end Lutils
