-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.Calendar
import Lutils.Shared.Cli
import Lutils.Shared.TimeUnits

namespace Lutils

open Linux
open Lutils.TimeUnits

namespace Mpstat

def reportTime (seconds : Int) : String × String :=
  let date := Std.Time.PlainDate.ofEpochDay (.ofInt (seconds / Int.ofNat secondsPerDay))
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  let day := two date.month.val.toNat ++ "/" ++ two date.day.val.toNat ++ "/" ++
    two (date.year.toInt % 100).toNat
  (day, (Calendar.clock seconds).render)

open scoped TextApplet in
def parseQuery (args : List String) : Except String (Option String) := do
  let opts ← cli% args ["-u", "-P" : required]
  unless opts.operands.isEmpty || opts.operands == ["0"] do
    throw "invalid arguments (see --help)"
  return opts.options.head?.map Prod.snd

/-- Keep counters as text until their row is selected for output. -/
def cpuRows (lines : List String) : List (String × List String) :=
  lines.filterMap fun line => do
    guard (line.startsWith "cpu")
    let key :: fields := wordsOf line | none
    return ((key.drop 3).copy, fields)

def cpuCount (cpus : List (String × List String)) (start : Nat := 0) : Nat :=
  cpus.foldl (fun count cpu =>
    match cpu.1.toNat? with
    | some n => max count (n + 1)
    | none => count) start

/-- The CPU limit covers every numeric label, even with gaps or unordered rows. -/
theorem cpuCount_le_iff (cpus : List (String × List String)) (start limit : Nat) :
    cpuCount cpus start ≤ limit ↔ start ≤ limit ∧
      ∀ cpu ∈ cpus, ∀ n, cpu.1.toNat? = some n → n < limit := by
  unfold cpuCount
  induction cpus generalizing start with
  | nil => simp
  | cons cpu rest ih =>
    rw [List.foldl_cons, ih]
    cases h : cpu.1.toNat? with
    | none => simp [h]
    | some n =>
      have bound : max start (n + 1) ≤ limit ↔ start ≤ limit ∧ n < limit := by omega
      simp [h, bound, and_assoc]

/-- Validate every member of the last `-P`, including those following `ALL`. -/
def selectCPUs (count : Nat) (query : Option String) : Except String (String → Bool) := do
  let some raw := query | return String.isEmpty
  let mut selected := []
  let mut all := false
  for key in raw.splitOn "," do
    if key == "ALL" then all := true
    else
      let n ← parseNumber key
      if n >= count then throw "not that many processors"
      selected := toString n :: selected
  return fun label => all || selected.contains label

#guard reportTime (-1) == ("12/31/69", "23:59:59")
#guard (parseQuery ["-u", "0"]).toOption == some none
#guard (parseQuery ["-P", "ALL", "-P03,1"]).toOption == some (some "03,1")
#guard (parseQuery ["-P"]).toOption.isNone
#guard (parseQuery ["1"]).toOption.isNone
#guard cpuCount (cpuRows ["cpu 5", "cpu3 3", "intr 8", "cpu1 2"]) == 4
#guard match selectCPUs 4 none, selectCPUs 4 (some "ALL"), selectCPUs 4 (some "03,1") with
  | .ok aggregate, .ok all, .ok chosen =>
    let labels := ["", "1", "2", "3"]
    labels.filter aggregate == [""] && labels.filter all == labels &&
      labels.filter chosen == ["1", "3"]
  | _, _, _ => false
#guard match selectCPUs 4 (some "ALL,4,bad") with
  | .error msg => msg == "not that many processors"
  | .ok _ => false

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
  let query ← IO.ofExcept (Mpstat.parseQuery args)
  let cpus := Mpstat.cpuRows (← rows "/proc/stat")
  let count := Mpstat.cpuCount cpus
  let keep ← IO.ofExcept (Mpstat.selectCPUs count query)
  let (date, clock) := Mpstat.reportTime (← Calendar.now)
  let release ← kernelValue "osrelease"
  let host ← kernelValue "hostname"
  IO.println s!"Linux {release} ({host})\t{date}\t_{architecture}_\t({count} CPU)\n"
  IO.println (clock ++ "     CPU    %usr   %nice    %sys %iowait    %irq   %soft  %steal  %guest   %idle")
  for (label, fields) in cpus do
    if keep label then
      IO.println (← IO.ofExcept (Mpstat.row clock (if label.isEmpty then "all" else label) fields))
  return exitOk

abbrev MpstatApplet := AppletTag "mpstat" runMpstat

end Lutils
