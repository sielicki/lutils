-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

@[extern "lu_softlimit_exec"] private opaque execLimited
    (args : @& Array String) (core fileSize openFiles cpu : @& Option UInt32) : IO Unit

private structure SoftLimits where
  core : Option UInt32 := none
  fileSize : Option UInt32 := none
  openFiles : Option UInt32 := none
  cpu : Option UInt32 := none

private structure SoftlimitCommand where
  program : String
  args : List String
  limits : SoftLimits

private def withLimit (limits : SoftLimits) (flag raw : String) : Except String SoftLimits := do
  let some n := raw.toNat? | throw s!"invalid limit: {raw}"
  if n > 2147483647 then throw s!"limit out of range: {raw}"
  let value := some n.toUInt32
  match flag with
  | "-c" => return { limits with core := value }
  | "-f" => return { limits with fileSize := value }
  | "-o" => return { limits with openFiles := value }
  | "-t" => return { limits with cpu := value }
  | _ => throw s!"unsupported option: {flag}"

/-- Consume only the wrapper options. The command owns the entire remaining argument list. -/
private def parseSoftlimit (args : List String) (limits : SoftLimits := {}) :
    Except String SoftlimitCommand := do
  match args with
  | [] | ["--"] => throw "missing command"
  | "--" :: program :: tail => return { program, args := tail, limits }
  | flag :: tail =>
    if !flag.startsWith "-" then return ⟨flag, tail, limits⟩
    let key := (flag.take 2).copy
    unless ["-c", "-f", "-o", "-t"].contains key do throw s!"unsupported option: {flag}"
    if flag.length > 2 then
      return ← parseSoftlimit tail (← withLimit limits key (flag.drop 2).copy)
    let raw :: rest := tail | throw s!"missing limit for {key}"
    parseSoftlimit rest (← withLimit limits key raw)

def runSoftlimit : Applet := Posix.command
    "softlimit [-c BYTES] [-f BYTES] [-o FILES] [-t SECONDS] [--] COMMAND [ARG]..." fun args => do
  let command ← IO.ofExcept (parseSoftlimit args)
  let limits := command.limits
  execLimited (command.program :: command.args).toArray
    limits.core limits.fileSize limits.openFiles limits.cpu

abbrev SoftlimitApplet := AppletTag "softlimit" runSoftlimit

end Lutils
