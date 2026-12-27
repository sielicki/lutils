-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

@[extern "lu_softlimit_exec"] private opaque execLimited
    (args : @& Array String) (core fileSize openFiles cpu : @& Option UInt32) : IO Unit

def runSoftlimit : Applet := Posix.command
    "softlimit [-c BYTES] [-f BYTES] [-o FILES] [-t SECONDS] [--] COMMAND [ARG]..." fun args => do
  let mut rest := args
  let mut core := none
  let mut fileSize := none
  let mut openFiles := none
  let mut cpu := none
  -- Stop at the command so its own flags and arguments pass through intact.
  while !rest.isEmpty do
    let flag :: tail := rest | break
    if flag == "--" then
      rest := tail
      break
    if !flag.startsWith "-" then break
    let key := (flag.take 2).copy
    unless ["-c", "-f", "-o", "-t"].contains key do Posix.invalid s!"unsupported option: {flag}"
    let values := if flag.length > 2 then (flag.drop 2).copy :: tail else tail
    let raw :: more := values | Posix.invalid s!"missing limit for {key}"
    let some n := raw.toNat? | Posix.invalid s!"invalid limit: {raw}"
    if n > 2147483647 then Posix.invalid s!"limit out of range: {raw}"
    let limit := some n.toUInt32
    match key with
    | "-c" => core := limit
    | "-f" => fileSize := limit
    | "-o" => openFiles := limit
    | _ => cpu := limit
    rest := more
  if rest.isEmpty then Posix.invalid "missing command"
  execLimited rest.toArray core fileSize openFiles cpu

abbrev SoftlimitApplet := AppletTag "softlimit" runSoftlimit

end Lutils
