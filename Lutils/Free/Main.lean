-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory
import Lutils.Shared.RoundUp
import Lutils.Shared.TimeUnits

namespace Lutils

open Linux

private def decimalUnits := ["kilo", "mega", "giga", "tera", "peta"]
private def binaryUnits := ["kibi", "mebi", "gibi", "tebi", "pebi"]

-- Short name, long name and help text, in getopt's ambiguity-reporting order.
private def freeOptions : List (String × String × String) :=
  [("b", "bytes", "show output in bytes")] ++
  decimalUnits.map (fun name => ("", name, s!"show output in {name}bytes")) ++
  (["k", "m", "g", "", ""].zip binaryUnits).map (fun (key, name) =>
    (key, name, s!"show output in {name}bytes")) ++
  [("h", "human", "show human-readable output"),
   ("", "si", "use powers of 1000 not 1024"),
   ("l", "lohi", "show detailed low and high memory statistics"),
   ("L", "line", "show output on a single line"),
   ("t", "total", "show total for RAM + swap"),
   ("v", "committed", "show committed memory and commit limit"),
   ("s", "seconds", "repeat printing every N seconds"),
   ("c", "count", "repeat printing N times, then exit"),
   ("w", "wide", "wide output"),
   ("", "help", "display this help and exit"),
   ("V", "version", "output version information and exit")]

private def freeTakesValue (name : String) := name == "count" || name == "seconds"

private def freeUsage : String := Id.run do
  let mut text := "\nUsage:\n free [options]\n\nOptions:\n"
  for (key, name, desc) in freeOptions do
    let value := if freeTakesValue name then " N" else ""
    let short := if key.isEmpty then "     " else s!" -{key}{value}, "
    let label := short ++ "--" ++ name ++ value
    let width := if name == "help" || name == "version" then 16 else 21
    if name == "help" then text := text ++ "\n"
    text := text ++ label ++ padLeft (width - label.length) ' ' "" ++ desc ++ "\n"
  return text ++ "\nFor more details see free(1)."

private def freeError (msg : String) : IO UInt32 := do
  reportError "free" msg
  IO.eprintln freeUsage
  return exitFail

private def microsPerMillisecond := TimeUnits.microsPerSecond / TimeUnits.millisPerSecond
private def microsecondDigits : Nat := 6
private def maxSleepMillis := TimeUnits.secondsPerMinute * TimeUnits.millisPerSecond

-- Truncate to microseconds before rounding up to IO.sleep's milliseconds.
private def freeInterval (raw : String) : Except String Nat := do
  let failure := s!"seconds argument failed: '{raw}'"
  let chars := raw.toList.dropWhile isAsciiSpace
  let negative := chars.head? == some '-'
  let digits := if negative || chars.head? == some '+' then chars.tail else chars
  let (whole, rest) := digits.span Char.isDigit
  if !rest.isEmpty && rest.head? != some '.' && rest.head? != some ',' then
    throw (failure ++ ": Invalid argument")
  if raw.isEmpty || !rest.tail.all Char.isDigit then throw failure
  let digits := rest.tail.take microsecondDigits
  let fraction := digits ++ List.replicate (microsecondDigits - digits.length) '0'
  let us := (String.ofList whole).toNat?.getD 0 * TimeUnits.microsPerSecond +
    (String.ofList fraction).toNat?.getD 0
  if negative || us == 0 then throw s!"seconds argument `{raw}' is not positive number"
  return ceilDiv us microsPerMillisecond

#guard (freeInterval "0.0000009").toOption.isNone
#guard (freeInterval "0.000001").toOption == some 1
#guard (freeInterval "1,001").toOption == some 1001
#guard (freeInterval "1.001001").toOption == some 1002

private def freeCount (raw : String) : IO Nat := do
  let failure := s!"failed to parse count argument: '{raw}'"
  let chars := raw.toList.dropWhile isAsciiSpace
  let negative := chars.head? == some '-'
  let digits := if negative || chars.head? == some '+' then chars.tail else chars
  let some count := (String.ofList digits).toNat? | throw (IO.userError failure)
  if negative || count == 0 || count > Int32.maxValue.toInt.toNat then
    throw (IO.userError (failure ++ ": Numerical result out of range"))
  return count

-- Three display characters allow 999 or 9.9, regardless of the unit base.
private def humanIntegerLimit : Nat := 1000
private def humanTenthsLimit : Nat := 100

/-- Round to the nearest tenth, breaking exact ties toward the even digit. -/
private def roundedTenths (bytes divisor : Nat) : Nat :=
  let scaled := bytes * 10
  let tenths := scaled / divisor
  let twiceRem := 2 * (scaled % divisor)
  if twiceRem > divisor || (twiceRem == divisor && tenths % 2 == 1) then tenths + 1 else tenths

-- Use the first unit that fits. Once the fractional digit no longer fits,
-- truncate the original value so a rounded tenth cannot carry into the units.
private def humanSize (base bytes : Nat) : String := Id.run do
  if bytes < humanIntegerLimit then return s!"{bytes}B"
  let mut divisor := 1
  for unit in ["K", "M", "G", "T", "P"] do
    divisor := divisor * base
    let suffix := if base == ByteUnits.decimalStep then unit else unit ++ "i"
    let tenths := roundedTenths bytes divisor
    if tenths < humanTenthsLimit then return s!"{tenths / 10}.{tenths % 10}{suffix}"
    let whole := bytes / divisor
    if whole < humanIntegerLimit || unit == "P" then return s!"{whole}{suffix}"
  return toString bytes

-- /proc/meminfo reports KiB even when the requested output uses SI units.
private def freeSize (base power : Nat) (human : Bool) (kib : Nat) : String :=
  let bytes := kib * ByteUnits.bytesPerKiB
  if human then humanSize base bytes else toString (bytes / base^power)

#guard freeSize 1024 1 true 999 == "999Ki"
#guard freeSize 1024 1 true 1000 == "1.0Mi"
#guard freeSize 1000 1 true 1000 == "1.0M"
#guard freeSize 1024 1 true 1280 == "1.2Mi"
#guard freeSize 1024 1 true 1792 == "1.8Mi"
#guard freeSize 1000 1 false 1000 == "1024"

namespace Free

/-- Only the counters common to line and table output, all in KiB. -/
structure Snapshot where
  total : Nat
  avail : Nat
  unused : Nat
  buffers : Nat
  cached : Nat
  swap : Nat
  swapFree : Nat

def snapshot (info : List String) : Except String Snapshot := do
  let read := parseCounter info
  let total ← read "MemTotal"
  let avail ← read "MemAvailable"
  let unused ← read "MemFree"
  let buffers ← read "Buffers"
  let cached := (← read "Cached") + (← read "SReclaimable")
  let swap ← read "SwapTotal"
  let swapFree ← read "SwapFree"
  return { total, avail, unused, buffers, cached, swap, swapFree }

def Snapshot.cacheTotal (s : Snapshot) : Nat := s.buffers + s.cached

def Snapshot.cacheColumns (s : Snapshot) (wide : Bool) : List Nat :=
  if wide then [s.buffers, s.cached] else [s.cacheTotal]

theorem cacheColumns_sum (s : Snapshot) (wide : Bool) :
    (s.cacheColumns wide).sum = s.cacheTotal := by
  cases wide <;> simp [Snapshot.cacheColumns, Snapshot.cacheTotal]

#guard ((snapshot ["MemTotal: 128 kB", "MemAvailable: 32 kB", "MemFree: 16 kB",
                   "Buffers: 1 kB", "Cached: 4 kB", "SReclaimable: 2 kB",
                   "SwapTotal: 8 kB", "SwapFree: 0 kB"]).toOption.map
                   (·.cacheColumns true)) == some [1, 6]
#guard match snapshot ["MemTotal: 128 kB", "SwapFree: bad"] with
  | .error msg => msg == "missing field: MemAvailable"
  | _ => false

end Free

private def freeSnapshot (flags : List String) (power : Nat) : IO Unit := do
  let info ← memInfo
  let s ← IO.ofExcept (Free.snapshot info)
  let base := if flags.contains "si" then ByteUnits.decimalStep else ByteUnits.binaryStep
  let format := freeSize base power (flags.contains "human")
  let column := fun n => padLeft 11 ' ' (format n)
  if flags.contains "line" then
    IO.println (s!"SwapUse {column (s.swap - s.swapFree)} CachUse {column s.cacheTotal} " ++
                s!" MemUse {column (s.total - s.avail)} MemFree {column s.unused} ")
    return
  let wide := flags.contains "wide"
  let cacheColumns := s.cacheColumns wide
  let cacheHeader := if wide then "    buffers       cache" else " buff/cache"
  IO.println s!"               total        used        free      shared {cacheHeader}   available"
  let row := fun (label : String) (values : List Nat) =>
    IO.println (label ++ padLeft (9 - label.length) ' ' "" ++ " ".intercalate (values.map column))
  let memory := [s.total, s.total - s.avail, s.unused]
  let swapValues := [s.swap, s.swap - s.swapFree, s.swapFree]
  row "Mem:" (memory ++ [← counter info "Shmem"] ++ cacheColumns ++ [s.avail])
  if flags.contains "lohi" then
    let optional := fun key => (parseCounter info key).toOption.getD 0
    let low := optional "LowTotal"
    let lowFree := if low == 0 then s.unused else optional "LowFree"
    let lowTotal := if low == 0 then s.total else low
    let high := optional "HighTotal"
    let highFree := optional "HighFree"
    row "Low:" [lowTotal, lowTotal - lowFree, lowFree]
    row "High:" [high, high - highFree, highFree]
  row "Swap:" swapValues
  if flags.contains "total" then row "Total:" (List.zipWith (· + ·) memory swapValues)
  if flags.contains "committed" then
    let limit ← counter info "CommitLimit"
    let used ← counter info "Committed_AS"
    row "Comm:" [limit, used, limit - used]

def runFree : Applet := fun prog args => do
  try
    let mut rest := args
    let mut operand := false
    let mut flags : List String := []
    let mut power : Option Nat := none
    let mut count : Option Nat := none
    let mut interval : Option Nat := none
    repeat
      let arg :: tail := rest | break
      rest := tail
      if arg == "--" then break
      if arg == "-" || !arg.startsWith "-" then
        operand := true
        continue
      let long := arg.startsWith "--"
      let mut chars := arg.toList.tail
      repeat
        let c :: more := chars | break
        chars := more
        let key := String.singleton c
        let opt := if long then ((arg.drop 2).copy.splitOn "=").headD "" else key
        let choices := freeOptions.filter fun (short, name, _) =>
          if long then name.startsWith opt else short == key
        let (_, name, _) :: others := choices | do
          if long then return ← freeError s!"unrecognized option '{arg}'"
          return ← freeError s!"invalid option -- '{key}'"
        if !others.isEmpty then
          let names := " ".intercalate (choices.map fun (_, n, _) => s!"'--{n}'")
          return ← freeError s!"option '{arg}' is ambiguous; possibilities: {names}"
        let attached : Bool := if long then arg.length > opt.length + 2 else !more.isEmpty
        if freeTakesValue name then
          let mut raw := if long then (arg.drop (opt.length + 3)).copy else String.ofList more
          unless attached do
            let value :: remaining := rest | do
              if long then return ← freeError s!"option '--{name}' requires an argument"
              return ← freeError s!"option requires an argument -- '{key}'"
            raw := value
            rest := remaining
          if name == "count" then count := some (← freeCount raw)
          else interval := some (← IO.ofExcept (freeInterval raw))
          break
        if long && attached then return ← freeError s!"option '--{name}' doesn't allow an argument"
        if name == "help" then
          IO.println freeUsage
          return exitOk
        if name == "version" then return ← versionAndExit prog
        if name == "bytes" || decimalUnits.contains name || binaryUnits.contains name then
          if power.isSome then throw (IO.userError "Multiple unit options don't make sense.")
          if decimalUnits.contains name then flags := "si" :: flags
          let units := if decimalUnits.contains name then decimalUnits else binaryUnits
          power := some (if name == "bytes" then 0 else units.idxOf name + 1)
        else flags := name :: flags
        if long then break
    if operand || !rest.isEmpty then
      IO.eprintln freeUsage
      return exitFail
    -- Zero denotes unlimited snapshots when only an interval was given.
    let mut remaining := count.getD (if interval.isSome then 0 else 1)
    repeat
      freeSnapshot flags (power.getD 1)
      if remaining == 1 then return exitOk
      remaining := remaining - 1
      unless flags.contains "line" do IO.println ""
      (← IO.getStdout).flush
      let mut delay := interval.getD TimeUnits.millisPerSecond
      while delay > 0 do
        let chunk := min delay maxSleepMillis
        IO.sleep chunk.toUInt32
        delay := delay - chunk
  catch e =>
    if isBrokenPipe e then return exitOk
    reportError prog (describeError e)
    return exitFail

abbrev FreeApplet := AppletTag "free" runFree

end Lutils
