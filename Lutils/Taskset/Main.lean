-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.ProcessId

namespace Lutils
open Linux

/-- Report a process's allowed CPU set. Read both representations from
the same procfs fields used by the kernel for arbitrary-width CPU masks. -/
def runTaskset : Applet := linuxApplet "taskset [-c] -p PID" fun args => do
  let (flags, operands) := args.span (·.startsWith "-")
  let [id] := operands | usageError
  let mut list := false
  let mut process := false
  for flag in flags do
    if flag == "-" then usageError
    for c in flag.toList.tail do
      match c with
      | 'p' => process := true
      | 'c' => list := true
      | _ => usageError
  let pid ← number id
  unless process && ProcessId.valid pid do usageError
  let info ← rows s!"/proc/{pid}/status"
  if list then
    let cpus ← field info "Cpus_allowed_list"
    IO.println s!"pid {pid}'s current affinity list: {cpus}"
  else
    let groups ← field info "Cpus_allowed"
    let digits := ((groups.replace "," "").toList.dropWhile (· == '0'))
    let mask := if digits.isEmpty then "0" else String.ofList digits
    IO.println s!"pid {pid}'s current affinity mask: {mask}"
  return exitOk

abbrev TasksetApplet := AppletTag "taskset" runTaskset

end Lutils
