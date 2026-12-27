-- SPDX-License-Identifier: Apache-2.0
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

private def hugetopOptions : List (String × Char) :=
  [("--numa", 'n'), ("--once", 'o'), ("--human", 'H'),
   ("--delay", 'd'), ("--help", 'h'), ("--version", 'V')]

private def hugetopError (message : String) : IO UInt32 := do
  reportError "hugetop" message
  IO.eprintln hugetopUsage
  return exitFail

-- A single snapshot never sleeps, but procps validates the delay even with -o.
private def checkDelay (arg : String) : IO Unit := do
  let raw := arg.toList.dropWhile isAsciiSpace
  let negative := raw.head? == some '-'
  let digits := if negative || raw.head? == some '+' then raw.tail else raw
  let some n := (String.ofList digits).toNat? | throw (IO.userError s!"illegal delay: '{arg}'")
  if n > (if negative then 2^63 else 2^63 - 1) then
    throw (IO.userError s!"illegal delay: '{arg}': Numerical result out of range")
  if negative || n == 0 then throw (IO.userError "delay must be positive integer")

-- Scale only sizes that convert exactly. HugePages_* counts have no size unit.
private def humanHugePage (line : String) : String := Id.run do
  let [key, value] := line.splitOn ":" | return line
  let [size, "kB"] := wordsOf value | return line
  let some kib := size.toNat? | return line
  if kib > 0 && kib % (1024^2) == 0 then return s!"{key}: {kib / (1024^2)} GiB"
  if kib > 0 && kib % 1024 == 0 then return s!"{key}: {kib / 1024} MiB"
  return s!"{key}: {kib} KiB"

private def printHugePages (info : List String) (human : Bool) : IO Unit := do
  for line in info do
    if line.contains "Huge" then IO.println (if human then humanHugePage line else line)

/-- Print one snapshot, optionally per NUMA node and with human-readable sizes. -/
def runHugetop : Applet := fun prog args => do
  try
    let mut numa := false
    let mut human := false
    let mut rest := args
    repeat
      let arg :: tail := rest | break
      rest := tail
      if arg == "--" then break
      if arg == "-" || !arg.startsWith "-" then continue
      let mut chars := arg.toList.tail
      if arg.startsWith "--" then
        let opt := (arg.splitOn "=").headD arg
        let some (_, flag) := hugetopOptions.find? (fun p => p.1 == opt)
          | return ← hugetopError s!"unrecognized option '{arg}'"
        if arg != opt then
          if flag != 'd' then return ← hugetopError s!"option '{opt}' doesn't allow an argument"
          checkDelay (arg.drop (opt.length + 1)).copy
          continue
        chars := [flag]
      repeat
        let flag :: more := chars | break
        chars := more
        match flag with
        | 'n' => numa := true
        | 'o' => pure ()
        | 'H' => human := true
        | 'h' => IO.println hugetopUsage; return exitOk
        | 'V' => return ← versionAndExit prog
        | 'd' =>
          if more.isEmpty then
            let value :: remaining := rest | do
              if arg == "--delay" then return ← hugetopError "option '--delay' requires an argument"
              return ← hugetopError "option requires an argument -- 'd'"
            rest := remaining
            checkDelay value
          else
            checkDelay (String.ofList more)
          break
        | _ => return ← hugetopError s!"invalid option -- '{flag}'"
    if numa then
      let root := "/sys/devices/system/node"
      let names ← entries root
      let ids := names.filterMap fun n => if n.startsWith "node" then (n.drop 4).copy.toNat? else none
      for id in ids.mergeSort do
        printHugePages (← rows s!"{root}/node{id}/meminfo") human
    else
      printHugePages (← memInfo) human
    return exitOk
  catch e =>
    if isBrokenPipe e then return exitOk
    reportError prog e.toString
    return exitFail

abbrev HugetopApplet := AppletTag "hugetop" runHugetop

end Lutils
