-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.Linux
import Lutils.Shared.Calendar
import Lutils.Shared.TimeUnits

namespace Lutils

open Linux

namespace Iostat

private def parseOptions (args : List String) : Option (String × List String) := do
  let mut flags := ""
  let mut devices := []
  for arg in args do
    if arg.startsWith "-" then
      if arg == "-" then none
      for c in arg.toList.tail do
        unless "cdtzkm".contains c do none
        flags := flags.push c
    else
      if arg.toNat?.isSome then none
      devices := (if arg.startsWith "/dev/" then (arg.drop 5).copy else arg) :: devices
  if flags.contains 'k' && flags.contains 'm' then none
  return (flags, devices)

private def cpuCount (stat : List String) : Nat := Id.run do
  let mut cpus := 1
  for line in stat do
    let key := (wordsOf line).headD ""
    if key.startsWith "cpu" then
      if let some n := (key.drop 3).copy.toNat? then cpus := max cpus (n + 1)
  return cpus

private def reportDate (seconds : Int) : String :=
  let day := Std.Time.PlainDate.ofEpochDay (.ofInt (seconds / Int.ofNat TimeUnits.secondsPerDay))
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  two day.month.val.toNat ++ "/" ++ two day.day.val.toNat ++ "/" ++
    two (day.year.toInt % 100).toNat

private def centisecondsPerSecond : Nat := 100
private def displayScale : Nat := 100

-- Converting a fraction to a percentage and a per-centisecond rate to a
-- per-second rate both multiply by 100 before rounding to hundredths.
private def rateScale : Nat := centisecondsPerSecond * displayScale

def hundredths (divisor count : Nat) : Nat :=
  (count * rateScale + divisor / 2) / max 1 divisor

private def formatRate (width value : Nat) : String :=
  let fraction := padLeft 2 '0' (toString (value % displayScale))
  padLeft width ' ' (toString (value / displayScale) ++ "." ++ fraction)

def percentages (ticks : List Nat) : List Nat :=
  ticks.map (hundredths ticks.sum)

private theorem rounding_error (ticks : List Nat) {d : Nat} (positive : 0 < d) :
    let scaled := (ticks.map (hundredths d)).sum * d
    let error := ticks.length * (d / 2)
    scaled ≤ ticks.sum * 10000 + error ∧ ticks.sum * 10000 ≤ scaled + error := by
  induction ticks with
  | nil => simp
  | cons x xs ih =>
    let numerator := x * 10000 + d / 2
    have rounded : hundredths d x = numerator / d := by
      rw [hundredths, show rateScale = 10000 by rfl, show max 1 d = d by omega]
    have lo := Nat.div_mul_le_self numerator d
    have hi := (Nat.div_lt_iff_lt_mul positive).mp (Nat.lt_succ_self (numerator / d))
    rw [Nat.succ_mul] at hi
    simp only [List.map_cons, List.sum_cons, List.length_cons, Nat.add_mul, Nat.one_mul, rounded]
    omega

/-- Rounding the six CPU columns can move their sum by at most 0.03 percentage points. -/
theorem percentages_sum (ticks : List Nat) (six : ticks.length = 6) (positive : 0 < ticks.sum) :
    9997 ≤ (percentages ticks).sum ∧ (percentages ticks).sum ≤ 10003 := by
  have bounds := rounding_error ticks positive
  rw [six] at bounds
  unfold percentages
  constructor <;> exact Nat.le_of_mul_le_mul_right (by omega) positive

private def cpuRow (line : String) : Except String String := do
  let "cpu" :: fields := wordsOf line | throw "missing CPU statistics"
  let [user, nice, system, idle, wait, irq, soft, steal] ← (fields.take 8).mapM parseNumber
    | throw "incomplete CPU statistics"
  -- guest and guest_nice have already been counted in user and nice.
  let times := [user, nice, system + irq + soft, wait, steal, idle]
  return "        " ++ " ".intercalate ((percentages times).map (formatRate 7))

private def uptime (text : String) : Except String Nat := do
  let [seconds, fraction] := ((wordsOf text).headD "").splitOn "." | throw "missing uptime"
  return (← parseNumber seconds) * centisecondsPerSecond + (← parseNumber fraction)

private def diskHeading (flags : String) : String × Nat :=
  -- Linux diskstats uses fixed accounting sectors even on 4K devices.
  let sectorBytes := 512
  let sectorsPerKiB := 1024 / sectorBytes
  let sectorsPerMiB := 1024 * sectorsPerKiB
  let (label, divisor) := if flags.contains 'k' then ("kB", sectorsPerKiB)
    else if flags.contains 'm' then ("MB", sectorsPerMiB) else ("Blk", 1)
  let unitLabel := padLeft 6 ' ' label
  ("Device:" ++ padLeft 15 ' ' "tps" ++ unitLabel ++ "_read/s" ++
    unitLabel ++ "_wrtn/s" ++ unitLabel ++ "_read" ++ unitLabel ++ "_wrtn", divisor)

-- Defer numeric parsing until after device selection and the partition check.
private structure Disk where
  name : String
  reads : String
  readSectors : String
  writes : String
  writeSectors : String

private def disk? (line : String) : Option Disk := do
  let _ :: _ :: name :: reads :: _ :: readSectors :: _ :: writes :: _ :: writeSectors :: _ :=
    wordsOf line | none
  return ⟨name, reads, readSectors, writes, writeSectors⟩

private def Disk.row (disk : Disk) (elapsed divisor : Nat) (skipIdle : Bool) :
    Except String (Option String) := do
  let transfers := (← parseNumber disk.reads) + (← parseNumber disk.writes)
  if transfers == 0 && skipIdle then return none
  let input ← parseNumber disk.readSectors
  let output ← parseNumber disk.writeSectors
  let rate := fun n => formatRate 12 (hundredths (elapsed * divisor) n)
  let fields := [disk.name ++ TextApplet.spaces (13 - disk.name.length),
    formatRate 8 (hundredths elapsed transfers), rate input, rate output,
    padLeft 10 ' ' (toString (input / divisor)), padLeft 10 ' ' (toString (output / divisor))]
  return some (" ".intercalate fields)

#guard parseOptions ["-dk", "/dev/sda"] == some ("dk", ["sda"])
#guard (parseOptions ["-k", "-m"]).isNone
#guard cpuCount ["cpu 0", "cpu3 0", "cpu1 0", "intr 0"] == 4
#guard reportDate 0 == "01/01/70"
#guard cpuRow "cpu 1 0 1 24 1 1 2 2 1 0" =
  .ok "           3.13    0.00   12.50    3.13    6.25   75.00"
#guard percentages [0, 0, 0, 0, 0, 0] == [0, 0, 0, 0, 0, 0]
#guard cpuRow "cpu0 1 2" = .error "missing CPU statistics"
#guard cpuRow "cpu 1 2" = .error "incomplete CPU statistics"
#guard cpuRow "cpu 1 bad" = .error "invalid number: bad"
#guard uptime "2.01 4.00" = .ok 201
#guard uptime "2 4.00" = .error "missing uptime"
#guard (diskHeading "m").2 == 2048 && (diskHeading "").2 == 1
#guard match disk? "8 0 sda 3 0 5 0 1 0 7 0" with
  | some disk => ((disk.row 200 (diskHeading "k").2 false).toOption.getD none).map wordsOf ==
      some ["sda", "2.00", "1.25", "1.75", "2", "3"]
  | none => false
#guard match disk? "8 0 sda 0 0 bad 0 0 0 bad" with
  | some disk => (disk.row 100 1 true).toOption == some none &&
      (disk.row 100 1 false).toOption.isNone
  | none => false

private def diskAverages (flags : String) (devices : List String) : IO Unit := do
  let elapsed ← IO.ofExcept (uptime (← textAt "/proc/uptime"))
  let (heading, divisor) := diskHeading flags
  IO.println heading
  let selected := devices.filter (· != "ALL")
  let skipIdle := flags.contains 'z' || devices.isEmpty
  for line in ← rows "/proc/diskstats" do
    let some disk := disk? line | continue
    if !selected.isEmpty then
      unless selected.contains disk.name do continue
    else if ← (System.FilePath.mk s!"/sys/class/block/{disk.name}/partition").pathExists then
      continue
    if let some row ← IO.ofExcept (disk.row elapsed divisor skipIdle) then IO.println row

end Iostat

open Iostat in
def runIostat : Applet :=
    linuxApplet "iostat [-cdtz] [-k|-m] [ALL|DEVICE...]" fun args => do
  let some (flags, devices) := parseOptions args | usageError
  let stat ← rows "/proc/stat"
  let cpus := cpuCount stat
  let seconds ← Calendar.now
  let date := reportDate seconds
  let release ← kernelValue "osrelease"
  let host ← kernelValue "hostname"
  IO.println s!"Linux {release} ({host}) \t{date} \t_{architecture}_\t({cpus} CPU)\n"
  if flags.contains 't' then IO.println s!"{date} {(Calendar.clock seconds).render}"
  if flags.contains 'c' || !flags.contains 'd' then
    let row ← IO.ofExcept (cpuRow (stat.headD ""))
    IO.println "avg-cpu:  %user   %nice %system %iowait  %steal   %idle"
    IO.println row
    IO.println ""
  if flags.contains 'd' || !flags.contains 'c' then
    diskAverages flags devices
    IO.println ""
  return exitOk

abbrev IostatApplet := AppletTag "iostat" runIostat

end Lutils
