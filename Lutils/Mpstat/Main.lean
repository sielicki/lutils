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

namespace Mpstat

structure Ticks where
  user : Nat
  nice : Nat
  system : Nat
  idle : Nat
  wait : Nat
  irq : Nat
  soft : Nat
  steal : Nat
  guest : Nat

def parseTicks (fields : List String) : Except String Ticks := do
  let [user, nice, system, idle, wait, irq, soft, steal, guest] ← (fields.take 9).mapM parseNumber
    | throw "incomplete CPU statistics"
  return { user, nice, system, idle, wait, irq, soft, steal, guest }

def Ticks.columns (t : Ticks) : List Nat :=
  [t.user - t.guest, t.nice, t.system, t.wait, t.irq, t.soft, t.steal, t.guest, t.idle]

/-- Guest time already belongs to the kernel's user count. Splitting it out
for display must preserve the total of the first eight counters. -/
theorem columns_sum (t : Ticks) (h : t.guest ≤ t.user) :
    t.columns.sum = t.user + t.nice + t.system + t.idle + t.wait + t.irq + t.soft + t.steal := by
  simp only [Ticks.columns, List.sum_cons, List.sum_nil]
  omega

def hundredths (total ticks : Nat) : Nat :=
  (ticks * 10000 + total / 2) / max total 1

/-- Each rounded percentage is at most 100.00, including on a zero-tick CPU. -/
theorem column_bound (values : List Nat) (ticks : Nat) (h : ticks ∈ values) :
    hundredths values.sum ticks ≤ 10000 := by
  have le : ticks ≤ values.sum := by
    obtain ⟨before, after, eq⟩ := List.append_of_mem h
    rw [eq, List.sum_append_nat, List.sum_cons]
    omega
  have pos : 0 < max values.sum 1 := by omega
  have bound : ticks * 10000 + values.sum / 2 < 10001 * max values.sum 1 := by omega
  exact Nat.le_of_lt_succ ((Nat.div_lt_iff_lt_mul pos).mpr bound)

private def percent (total ticks : Nat) : String :=
  let p := hundredths total ticks
  padLeft 7 ' ' (toString (p / 100) ++ "." ++ padLeft 2 '0' (toString (p % 100)))

def row (clock label : String) (fields : List String) : Except String String := do
  let values := (← parseTicks fields).columns
  let percentages := values.map (percent values.sum)
  return clock ++ "    " ++ padLeft 4 ' ' label ++ " " ++ " ".intercalate percentages

#guard ((parseTicks (wordsOf "12 1 2 30 3 4 5 6 7 1")).toOption.map (·.columns)) ==
  some [5, 1, 2, 3, 4, 5, 6, 7, 30]
#guard match parseTicks ["1", "bad"] with
  | .error msg => msg == "invalid number: bad"
  | _ => false
#guard match parseTicks ["1", "2"] with
  | .error msg => msg == "incomplete CPU statistics"
  | _ => false
#guard percent 0 0 == "   0.00"
#guard percent 32 1 == "   3.13"
#guard percent 1 1 == " 100.00"

end Mpstat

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
      IO.println (← IO.ofExcept (Mpstat.row clock (if label.isEmpty then "all" else label) fields))
  return exitOk

abbrev MpstatApplet := AppletTag "mpstat" runMpstat

end Lutils
