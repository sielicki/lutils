-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.Calendar

namespace Lutils

open Linux

private def iostatHeading (stat : List String) (timestamp : Bool) : IO Unit := do
  let mut cpus := 1
  for line in stat do
    let key := (wordsOf line).headD ""
    if key.startsWith "cpu" then
      if let some n := (key.drop 3).copy.toNat? then cpus := max cpus (n + 1)
  let seconds ← Calendar.now
  let day := Std.Time.PlainDate.ofEpochDay (.ofInt (seconds / 86400))
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  let date := two day.month.val.toNat ++ "/" ++ two day.day.val.toNat ++ "/" ++
    two (day.year.toInt % 100).toNat
  let release ← kernelValue "osrelease"
  let host ← kernelValue "hostname"
  IO.println s!"Linux {release} ({host}) \t{date} \t_{architecture}_\t({cpus} CPU)\n"
  if timestamp then
    let clock := (seconds % 86400).toNat
    IO.println s!"{date} {two (clock / 3600)}:{two (clock / 60 % 60)}:{two (clock % 60)}"

-- Format a rate in hundredths, rounding only once after unit conversion.
private def iostatRate (width count divisor : Nat) : String :=
  let value := (count * 100 + divisor / 2) / max 1 divisor
  padLeft width ' ' (toString (value / 100) ++ "." ++ padLeft 2 '0' (toString (value % 100)))

private def cpuAverages (stat : List String) : IO Unit := do
  let "cpu" :: fields := wordsOf (stat.headD "") | throw (IO.userError "missing CPU statistics")
  let [user, nice, system, idle, wait, irq, soft, steal] ← (fields.take 8).mapM number
    | throw (IO.userError "incomplete CPU statistics")
  -- guest and guest_nice have already been counted in user and nice.
  let times := [user, nice, system + irq + soft, wait, steal, idle]
  let total := times.sum
  IO.println "avg-cpu:  %user   %nice %system %iowait  %steal   %idle"
  IO.println ("        " ++ " ".intercalate (times.map fun ticks => iostatRate 7 (100 * ticks) total))

private def diskAverages (flags : String) (devices : List String) : IO Unit := do
  let [seconds, fraction] := ((wordsOf (← textAt "/proc/uptime")).headD "").splitOn "."
    | throw (IO.userError "missing uptime")
  let elapsed := (← number seconds) * 100 + (← number fraction)
  -- Linux diskstats counts sectors of 512 bytes even on 4K devices.
  let (label, divisor) := if flags.contains 'k' then ("kB", 2)
    else if flags.contains 'm' then ("MB", 2048) else ("Blk", 1)
  let unitLabel := padLeft 6 ' ' label
  IO.println ("Device:" ++ padLeft 15 ' ' "tps" ++ unitLabel ++ "_read/s" ++
    unitLabel ++ "_wrtn/s" ++ unitLabel ++ "_read" ++ unitLabel ++ "_wrtn")
  let selected := devices.filter (· != "ALL")
  for line in ← rows "/proc/diskstats" do
    let _ :: _ :: name :: reads :: _ :: readSectors :: _ :: writes :: _ :: writeSectors :: _ :=
      wordsOf line | continue
    if !selected.isEmpty then
      unless selected.contains name do continue
    else if ← (System.FilePath.mk s!"/sys/class/block/{name}/partition").pathExists then
      continue
    let transfers := (← number reads) + (← number writes)
    if transfers == 0 && (flags.contains 'z' || devices.isEmpty) then continue
    let input ← number readSectors
    let output ← number writeSectors
    let fields := [name ++ TextApplet.spaces (13 - name.length), iostatRate 8 (transfers * 100) elapsed,
      iostatRate 12 (input * 100) (elapsed * divisor), iostatRate 12 (output * 100) (elapsed * divisor),
      padLeft 10 ' ' (toString (input / divisor)), padLeft 10 ' ' (toString (output / divisor))]
    IO.println (" ".intercalate fields)

def runIostat : Applet :=
    linuxApplet "iostat [-cdtz] [-k|-m] [ALL|DEVICE...]" fun args => do
  let mut flags := ""
  let mut devices := []
  for arg in args do
    if arg.startsWith "-" then
      if arg == "-" then usageError
      for c in arg.toList.tail do
        unless "cdtzkm".contains c do usageError
        flags := flags.push c
    else
      if arg.toNat?.isSome then usageError
      devices := (if arg.startsWith "/dev/" then (arg.drop 5).copy else arg) :: devices
  if flags.contains 'k' && flags.contains 'm' then usageError
  let stat ← rows "/proc/stat"
  iostatHeading stat (flags.contains 't')
  if flags.contains 'c' || !flags.contains 'd' then
    cpuAverages stat
    IO.println ""
  if flags.contains 'd' || !flags.contains 'c' then
    diskAverages flags devices
    IO.println ""
  return exitOk

abbrev IostatApplet := AppletTag "iostat" runIostat

end Lutils
