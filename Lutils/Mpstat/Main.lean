-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.Calendar

namespace Lutils

open Linux

private def mpstatTime : IO (String × String) := do
  let seconds ← Calendar.now
  let date := Std.Time.PlainDate.ofEpochDay (.ofInt (seconds / 86400))
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  let day := two date.month.val.toNat ++ "/" ++ two date.day.val.toNat ++ "/" ++
    two (date.year.toInt % 100).toNat
  let clock := (seconds % 86400).toNat
  return (day, s!"{two (clock / 3600)}:{two (clock / 60 % 60)}:{two (clock % 60)}")

private def mpstatPercent (total ticks : Nat) : String :=
  let p := (ticks * 10000 + total / 2) / max total 1
  padLeft 7 ' ' (toString (p / 100) ++ "." ++ padLeft 2 '0' (toString (p % 100)))

private def mpstatRow (clock label : String) (fields : List String) : IO Unit := do
  let [user, nice, system, idle, wait, irq, soft, steal, guest] ← (fields.take 9).mapM number
    | throw (IO.userError "incomplete CPU statistics")
  -- The kernel already includes guest ticks in the user counter.
  let values := [user - guest, nice, system, wait, irq, soft, steal, guest, idle]
  let percentages := values.map (mpstatPercent values.sum)
  IO.println (clock ++ "    " ++ padLeft 4 ' ' label ++ " " ++ " ".intercalate percentages)

def runMpstat : Applet := TextApplet.run "mpstat [-u] [-P CPU[,CPU]...|ALL] [0]" fun args => do
  let opts ← TextApplet.parse args ["-u"] ["-P"]
  unless opts.operands.isEmpty || opts.operands == ["0"] do usageError
  let mut count := 0
  let mut cpus := #[]
  for line in ← rows "/proc/stat" do
    unless line.startsWith "cpu" do continue
    let key :: fields := wordsOf line | continue
    let label := (key.drop 3).copy
    if let some n := label.toNat? then count := max count (n + 1)
    cpus := cpus.push (label, fields)
  let mut selected := if opts.options.isEmpty then [""] else []
  let mut all := false
  if !opts.options.isEmpty then
    for key in (opts.get "-P" "").splitOn "," do
      if key == "ALL" then all := true
      else
        let n ← number key
        if n >= count then throw (IO.userError "not that many processors")
        selected := toString n :: selected
  let (date, clock) ← mpstatTime
  let release ← kernelValue "osrelease"
  let host ← kernelValue "hostname"
  IO.println s!"Linux {release} ({host})\t{date}\t_{architecture}_\t({count} CPU)\n"
  IO.println (clock ++ "     CPU    %usr   %nice    %sys %iowait    %irq   %soft  %steal  %guest   %idle")
  for (label, fields) in cpus do
    if all || selected.contains label then
      mpstatRow clock (if label.isEmpty then "all" else label) fields
  return exitOk

abbrev MpstatApplet := AppletTag "mpstat" runMpstat

end Lutils
