-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils

open Linux

private def hugetopUsage := "\nUsage:\n hugetop [options]\n\nOptions:\n" ++
  " -d, --delay <secs>  delay updates\n" ++
  " -n, --numa          display per NUMA nodes Huge pages information\n" ++
  " -o, --once          only display once, then exit\n" ++
  " -H, --human         display human-readable output\n\n" ++
  " -h, --help     display this help and exit\n" ++
  " -V, --version  output version information and exit"

namespace Hugetop

private def hugetopOptions : List (String × Char) :=
  [("--numa", 'n'), ("--once", 'o'), ("--human", 'H'),
   ("--delay", 'd'), ("--help", 'h'), ("--version", 'V')]

-- A single snapshot never sleeps, but procps validates the delay even with -o.
private def checkDelay (arg : String) : Except String Unit := do
  let raw := arg.toList.dropWhile isAsciiSpace
  let negative := raw.head? == some '-'
  let digits := if negative || raw.head? == some '+' then raw.tail else raw
  let some n := (String.ofList digits).toNat? | throw s!"illegal delay: '{arg}'"
  let bound := if negative then Int64.minValue.toInt.natAbs else Int64.maxValue.toInt.toNat
  if n > bound then
    throw s!"illegal delay: '{arg}': Numerical result out of range"
  if negative || n == 0 then throw "delay must be positive integer"

inductive Command where
  | snapshot (numa human : Bool)
  | help
  | version
  | usageError (message : String)
  deriving BEq

-- Delay values are consumed before interpreting options, even "--" or "--help".
def parse (args : List String) : Except String Command := do
  let mut numa := false
  let mut human := false
  let mut missingDelay : Option String := none
  for arg in args do
    if missingDelay.isSome then
      checkDelay arg
      missingDelay := none
      continue
    if arg == "--" then break
    if arg == "-" || !arg.startsWith "-" then continue
    let mut chars := arg.toList.tail
    if arg.startsWith "--" then
      let opt := (arg.splitOn "=").headD arg
      let some (_, flag) := hugetopOptions.find? (fun p => p.1 == opt)
        | return .usageError s!"unrecognized option '{arg}'"
      if arg != opt then
        if flag != 'd' then return .usageError s!"option '{opt}' doesn't allow an argument"
        checkDelay (arg.drop (opt.length + 1)).copy
        continue
      chars := [flag]
    for flag in chars, i in [:chars.length] do
      match flag with
      | 'n' => numa := true
      | 'o' => pure ()
      | 'H' => human := true
      | 'h' => return .help
      | 'V' => return .version
      | 'd' =>
        let more := chars.drop (i + 1)
        if more.isEmpty then
          missingDelay := some (if arg == "--delay" then "option '--delay' requires an argument"
                                else "option requires an argument -- 'd'")
        else
          checkDelay (String.ofList more)
        break
      | _ => return .usageError s!"invalid option -- '{flag}'"
  if let some msg := missingDelay then return .usageError msg
  return .snapshot numa human

#guard (parse ["-onHd60", "--", "--invalid"]).toOption == some (.snapshot true true)
#guard (parse ["--delay", " +1", "-ohx"]).toOption == some .help
#guard (parse ["-od"]).toOption == some (.usageError "option requires an argument -- 'd'")
#guard (parse ["--delay=9223372036854775807", "-h"]).toOption == some .help
#guard match checkDelay "-9223372036854775808" with
  | .error msg => msg == "delay must be positive integer"
  | _ => false
#guard match parse ["-d", "--help"] with
  | .error msg => msg == "illegal delay: '--help'"
  | _ => false
#guard match parse ["--delay=9223372036854775808", "-h"] with
  | .error msg => msg.endsWith "Numerical result out of range"
  | _ => false

inductive Size where
  | kib (n : Nat)
  | mib (n : Nat)
  | gib (n : Nat)

private def kibPerMiB := ByteUnits.binaryStep
private def kibPerGiB := ByteUnits.binaryStep * kibPerMiB

def Size.ofKiB (n : Nat) : Size :=
  if n > 0 ∧ kibPerGiB ∣ n then .gib (n / kibPerGiB)
  else if n > 0 ∧ kibPerMiB ∣ n then .mib (n / kibPerMiB)
  else .kib n

def Size.toKiB : Size → Nat
  | .kib n => n
  | .mib n => n * kibPerMiB
  | .gib n => n * kibPerGiB

/-- Human-readable sizes preserve the exact kernel counter. -/
theorem Size.toKiB_ofKiB (n : Nat) : (Size.ofKiB n).toKiB = n := by
  unfold Size.ofKiB
  split
  next h => exact Nat.div_mul_cancel h.2
  split
  next h => exact Nat.div_mul_cancel h.2
  rfl

-- HugePages_* counts have no size unit. Preserve them and any unfamiliar rows.
private def humanHugePage (line : String) : String := Id.run do
  let [key, value] := line.splitOn ":" | return line
  let [size, "kB"] := wordsOf value | return line
  let some kib := size.toNat? | return line
  match Size.ofKiB kib with
  | .gib n => return s!"{key}: {n} GiB"
  | .mib n => return s!"{key}: {n} MiB"
  | .kib n => return s!"{key}: {n} KiB"

def snapshotLine? (human : Bool) (line : String) : Option String :=
  if line.contains "Huge" then some (if human then humanHugePage line else line) else none

def nodeIds (names : List String) : List Nat :=
  let ids := names.filterMap fun n => (n.dropPrefix? "node").bind (·.copy.toNat?)
  ids.mergeSort

#guard nodeIds ["node10", "online", "node2", "nodeX"] == [2, 10]
#guard snapshotLine? false "Hugepagesize:  2048 kB" == some "Hugepagesize:  2048 kB"
#guard ["MemFree: 10 kB", "HugePages_Total:  4", "Node 2 AnonHugePages: 1048576 kB",
        "Hugepagesize: 2048 kB", "Hugetlb: 1025 kB", "Hugetlb: 0 kB"].filterMap (snapshotLine? true) ==
  ["HugePages_Total:  4", "Node 2 AnonHugePages: 1 GiB", "Hugepagesize: 2 MiB",
   "Hugetlb: 1025 KiB", "Hugetlb: 0 KiB"]

end Hugetop

private def printHugePages (info : List String) (human : Bool) : IO Unit := do
  for line in info do
    if let some row := Hugetop.snapshotLine? human line then IO.println row

/-- Print one snapshot, optionally per NUMA node and with human-readable sizes. -/
def runHugetop : Applet := fun prog args => do
  try
    match ← IO.ofExcept (Hugetop.parse args) with
    | .help => IO.println hugetopUsage
    | .version => return ← versionAndExit prog
    | .usageError msg =>
      reportError "hugetop" msg
      IO.eprintln hugetopUsage
      return exitFail
    | .snapshot true human =>
      let root := "/sys/devices/system/node"
      for id in Hugetop.nodeIds (← entries root) do
        printHugePages (← rows s!"{root}/node{id}/meminfo") human
    | .snapshot false human => printHugePages (← memInfo) human
    return exitOk
  catch e =>
    if isBrokenPipe e then return exitOk
    reportError prog e.toString
    return exitFail

abbrev HugetopApplet := AppletTag "hugetop" runHugetop

end Lutils
