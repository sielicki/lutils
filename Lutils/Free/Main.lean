-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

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

-- Parse decimal seconds with either radix character. IO.sleep takes milliseconds.
private def freeInterval (raw : String) : IO Nat := do
  let failure := s!"seconds argument failed: '{raw}'"
  let chars := raw.toList.dropWhile isAsciiSpace
  let negative := chars.head? == some '-'
  let digits := if negative || chars.head? == some '+' then chars.tail else chars
  let (whole, rest) := digits.span Char.isDigit
  if !rest.isEmpty && rest.head? != some '.' && rest.head? != some ',' then
    throw (IO.userError (failure ++ ": Invalid argument"))
  if raw.isEmpty || !rest.tail.all Char.isDigit then throw (IO.userError failure)
  let fraction := (rest.tail.take 6 ++ "000000".toList).take 6
  let us := (String.ofList whole).toNat?.getD 0 * 1000000 + (String.ofList fraction).toNat?.getD 0
  if negative || us == 0 then throw (IO.userError s!"seconds argument `{raw}' is not positive number")
  return (us + 999) / 1000

private def freeCount (raw : String) : IO Nat := do
  let failure := s!"failed to parse count argument: '{raw}'"
  let chars := raw.toList.dropWhile isAsciiSpace
  let negative := chars.head? == some '-'
  let digits := if negative || chars.head? == some '+' then chars.tail else chars
  let some count := (String.ofList digits).toNat? | throw (IO.userError failure)
  if negative || count == 0 || count >= 2^31 then
    throw (IO.userError (failure ++ ": Numerical result out of range"))
  return count

-- Human output fits three numeric characters. Keep one decimal when it fits.
private def freeSize (base power : Nat) (human : Bool) (kib : Nat) : String := Id.run do
  let bytes := kib * 1024
  if !human then return toString (bytes / base^power)
  if bytes < 1000 then return s!"{bytes}B"
  let mut divisor := 1
  for unit in ["K", "M", "G", "T", "P"] do
    divisor := divisor * base
    let suffix := if base == 1000 then unit else unit ++ "i"
    let tenths := bytes * 10 / divisor
    let rem := bytes * 10 % divisor
    let roundUp := rem * 2 > divisor || (rem * 2 == divisor && tenths % 2 == 1)
    let rounded := if roundUp then tenths + 1 else tenths
    if rounded < 100 then return s!"{rounded / 10}.{rounded % 10}{suffix}"
    if bytes / divisor < 1000 || unit == "P" then return s!"{bytes / divisor}{suffix}"
  return toString bytes

private def freeSnapshot (flags : List String) (power : Nat) : IO Unit := do
  let info ← memInfo
  let total ← counter info "MemTotal"
  let avail ← counter info "MemAvailable"
  let unused ← counter info "MemFree"
  let buffers ← counter info "Buffers"
  let cached := (← counter info "Cached") + (← counter info "SReclaimable")
  let swap ← counter info "SwapTotal"
  let swapFree ← counter info "SwapFree"
  let base := if flags.contains "si" then 1000 else 1024
  let format := freeSize base power (flags.contains "human")
  let column := fun n => padLeft 11 ' ' (format n)
  if flags.contains "line" then
    IO.println (s!"SwapUse {column (swap - swapFree)} CachUse {column (buffers + cached)} " ++
                s!" MemUse {column (total - avail)} MemFree {column unused} ")
    return
  let wide := flags.contains "wide"
  let cacheColumns := if wide then [buffers, cached] else [buffers + cached]
  let cacheHeader := if wide then "    buffers       cache" else " buff/cache"
  IO.println s!"               total        used        free      shared {cacheHeader}   available"
  let row := fun (label : String) (values : List Nat) =>
    IO.println (label ++ padLeft (9 - label.length) ' ' "" ++ " ".intercalate (values.map column))
  let memory := [total, total - avail, unused]
  let swapValues := [swap, swap - swapFree, swapFree]
  row "Mem:" (memory ++ [← counter info "Shmem"] ++ cacheColumns ++ [avail])
  if flags.contains "lohi" then
    let optional := fun key => ((wordsOf ((field? info key).getD "")).headD "").toNat?.getD 0
    let low := optional "LowTotal"
    let lowFree := if low == 0 then unused else optional "LowFree"
    let lowTotal := if low == 0 then total else low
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
          else interval := some (← freeInterval raw)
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
      let mut delay := interval.getD 1000
      while delay > 0 do
        IO.sleep (min delay 60000).toUInt32
        delay := delay - 60000
  catch e =>
    if isBrokenPipe e then return exitOk
    reportError prog (describeError e)
    return exitFail

abbrev FreeApplet := AppletTag "free" runFree

end Lutils
