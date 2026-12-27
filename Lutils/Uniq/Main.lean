-- SPDX-License-Identifier: Apache-2.0
/- Uniq utility implementation (subset: no obsolete `+N`/`-N` operand syntax). -/
import Lutils.Shared.Common
import Lutils.Shared.Locale
import Lutils.Uniq.Runs

namespace Lutils

private inductive SeparateMode where
  | none | separate | prepend | append | both
  deriving BEq

private structure UniqOptions where
  unicode : Bool := false
  count : Bool := false
  repeated : Bool := false
  allRepeated : Bool := false
  group : Bool := false
  mode : SeparateMode := .none
  unique : Bool := false
  ignoreCase : Bool := false
  skipFields : Nat := 0
  skipChars : Nat := 0
  checkChars : Option Nat := none
  zero : Bool := false
  files : List String := []

/-- In the C locale every byte is a comparison unit, even in valid UTF-8.
For Unicode locales preserve the existing byte fallback for malformed records. -/
def Uniq.charUnits (unicode : Bool) (record : ByteArray) : List ByteArray :=
  match if unicode then String.fromUTF8? record else none with
  | some s => s.toList.map (fun c => (String.singleton c).toUTF8)
  | none => record.data.toList.map (fun b => ByteArray.mk #[b])

/-- In the C locale, skipping n units preserves exactly the remaining bytes. -/
theorem Uniq.skip_bytes (record : ByteArray) (n : Nat) :
    ((Uniq.charUnits false record).drop n).map (·.data.toList) =
      (record.data.toList.drop n).map (fun b => [b]) := by
  simp [Uniq.charUnits, Function.comp_def]

private def isBlankUnit (unit : ByteArray) : Bool :=
  unit == " ".toUTF8 || unit == "\t".toUTF8

private def foldUnit (unit : ByteArray) : ByteArray :=
  match String.fromUTF8? unit with
  | some s => s.toUpper.toUTF8
  | none => unit

/-- Skip `n` fields: each field is a run of blanks followed by a run of
non-blanks, matching `uniq`'s field notion. -/
def skipFieldsOf (n : Nat) (units : List ByteArray) : List ByteArray := Id.run do
  let mut rest := units
  for _ in [0:n] do
    if rest.isEmpty then break
    rest := rest.dropWhile isBlankUnit
    rest := rest.dropWhile (fun u => !isBlankUnit u)
  return rest

/-- The comparison key for a line after field/character skipping, optional
truncation, and optional case folding. -/
def uniqKey (opts : UniqOptions) (line : ByteArray) : List ByteArray :=
  let skipped := (skipFieldsOf opts.skipFields (Uniq.charUnits opts.unicode line)).drop opts.skipChars
  let limited := match opts.checkChars with
    | some w => skipped.take w
    | none => skipped
  if opts.ignoreCase then limited.map foldUnit else limited

private def splitRecords (data : ByteArray) (zero : Bool) : List ByteArray := Id.run do
  let delim : UInt8 := if zero then 0 else 10
  let mut records : List ByteArray := []
  let mut current := ByteArray.empty
  for byte in data do
    if byte == delim then
      records := current :: records
      current := ByteArray.empty
    else
      current := current.push byte
  if !data.isEmpty && data.data.getD (data.size - 1) 0 != delim then
    records := current :: records
  return records.reverse

/-- Consecutive runs sharing a key, keeping every line for `-D`/`--group`. -/
def uniqGroups (opts : UniqOptions) (lines : List ByteArray) :
    List (List ByteArray) :=
  Uniq.runs (uniqKey opts) lines

#guard uniqGroups {} [] == []
#guard uniqGroups { skipChars := 1 } ["éa".toUTF8, "êa".toUTF8] ==
  [["éa".toUTF8], ["êa".toUTF8]]
#guard uniqGroups { unicode := true, skipChars := 1 } ["éa".toUTF8, "êa".toUTF8] ==
  [["éa".toUTF8, "êa".toUTF8]]
#guard uniqGroups { checkChars := some 1 } ["éa".toUTF8, "êa".toUTF8] ==
  [["éa".toUTF8, "êa".toUTF8]]
#guard uniqGroups { ignoreCase := true } ["a".toUTF8, "A".toUTF8, "b".toUTF8, "a".toUTF8] ==
  [["a".toUTF8, "A".toUTF8], ["b".toUTF8], ["a".toUTF8]]
#guard uniqGroups { skipFields := 1 } ["X a".toUTF8, "Y a".toUTF8] ==
  [["X a".toUTF8, "Y a".toUTF8]]
#guard uniqGroups { checkChars := some 0 } [ByteArray.empty, "x".toUTF8] ==
  [[ByteArray.empty, "x".toUTF8]]

private def renderGroups (opts : UniqOptions) (lines : List ByteArray) : ByteArray :=
  let delim : UInt8 := if opts.zero then 0 else 10
  let terminator := ByteArray.mk #[delim]
  let groups := uniqGroups opts lines
  let blankBefore (i : Nat) : ByteArray :=
    match opts.mode with
    | .separate => if i == 0 then ByteArray.empty else terminator
    | .prepend => terminator
    | .both => terminator
    | _ => ByteArray.empty
  let blankAfter (isLast : Bool) : ByteArray :=
    match opts.mode with
    | .append => terminator
    | .both => if isLast then terminator else ByteArray.empty
    | _ => ByteArray.empty
  Id.run do
    let mut out := ByteArray.empty
    if opts.allRepeated || opts.group then
      let shown := if opts.group then groups else groups.filter (fun g => g.length > 1)
      let total := shown.length
      let mut i := 0
      for group in shown do
        out := out ++ blankBefore i
        for line in group do
          out := out ++ line ++ terminator
        i := i + 1
        out := out ++ blankAfter (i == total)
    else
      for group in groups do
        let keep := (!opts.repeated || group.length > 1) &&
          (!opts.unique || group.length == 1)
        if keep then
          match group.head? with
          | some line =>
              if opts.count then
                out := out ++ (padLeft 7 ' ' (toString group.length) ++ " ").toUTF8 ++
                  line ++ terminator
              else
                out := out ++ line ++ terminator
          | none => pure ()
    return out

/-- `uniq [OPTION]... [INPUT [OUTPUT]]`: filter adjacent duplicate lines. -/
def runUniq : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "uniq [OPTION]... [INPUT [OUTPUT]]" args then
    return code
  let mut opts : UniqOptions := {}
  let arr := args.toArray
  let mut i := 0
  let mut literal := false
  let tryMsg := s!"Try '{prog} --help' for more information."
  while i < arr.size do
    let arg := arr.getD i ""
    i := i + 1
    if literal then
      opts := { opts with files := opts.files ++ [arg] }
    else if arg == "--" then
      literal := true
    else if arg == "-" || !arg.startsWith "-" then
      opts := { opts with files := opts.files ++ [arg] }
    else if arg.startsWith "--" then
      let (name, value) := match arg.splitOn "=" with
        | n :: rest => (n, if rest.isEmpty then none else some ("=".intercalate rest))
        | [] => (arg, none)
      match name with
      | "--count" => opts := { opts with count := true }
      | "--repeated" => opts := { opts with repeated := true }
      | "--unique" => opts := { opts with unique := true }
      | "--ignore-case" => opts := { opts with ignoreCase := true }
      | "--zero-terminated" => opts := { opts with zero := true }
      | "--all-repeated" =>
          match value with
          | none | some "none" => opts := { opts with allRepeated := true }
          | some "separate" => opts := { opts with allRepeated := true, mode := .separate }
          | some "prepend" => opts := { opts with allRepeated := true, mode := .prepend }
          | some bad =>
              reportError prog s!"invalid argument '{bad}' for '--all-repeated'"
              IO.eprintln tryMsg
              return exitFail
      | "--group" =>
          match value with
          | none | some "separate" => opts := { opts with group := true, mode := .separate }
          | some "prepend" => opts := { opts with group := true, mode := .prepend }
          | some "append" => opts := { opts with group := true, mode := .append }
          | some "both" => opts := { opts with group := true, mode := .both }
          | some bad =>
              reportError prog s!"invalid argument '{bad}' for '--group'"
              IO.eprintln tryMsg
              return exitFail
      | "--skip-fields" | "--skip-chars" | "--check-chars" =>
          let value ← match value with
            | some v => pure v
            | none =>
                match arr[i]? with
                | some v => i := i + 1; pure v
                | none =>
                    reportError prog s!"option '{name}' requires an argument"
                    IO.eprintln tryMsg
                    return exitFail
          let what := if name == "--skip-fields" then "fields to skip"
            else if name == "--skip-chars" then "bytes to skip" else "bytes to compare"
          match value.toNat? with
          | none =>
              reportError prog s!"{value}: invalid number of {what}"
              return exitFail
          | some n =>
              opts := if name == "--skip-fields" then { opts with skipFields := n }
                else if name == "--skip-chars" then { opts with skipChars := n }
                else { opts with checkChars := some n }
      | _ =>
          reportError prog s!"unrecognized option '{arg}'"
          IO.eprintln tryMsg
          return exitFail
    else
      let chars := (arg.drop 1).toString.toList
      let mut j := 0
      let mut consumedNext := false
      while j < chars.length do
        let c := chars.getD j ' '
        j := j + 1
        match c with
        | 'c' => opts := { opts with count := true }
        | 'd' => opts := { opts with repeated := true }
        | 'D' => opts := { opts with allRepeated := true }
        | 'u' => opts := { opts with unique := true }
        | 'i' => opts := { opts with ignoreCase := true }
        | 'z' => opts := { opts with zero := true }
        | 'f' | 's' | 'w' =>
            let rest := String.ofList (chars.drop j)
            let value ←
              if !rest.isEmpty then pure rest
              else match arr[i]? with
                | some v => consumedNext := true; pure v
                | none =>
                    reportError prog s!"option requires an argument -- '{c}'"
                    IO.eprintln tryMsg
                    return exitFail
            let what := if c == 'f' then "fields to skip"
              else if c == 's' then "bytes to skip" else "bytes to compare"
            match value.toNat? with
            | none =>
                reportError prog s!"{value}: invalid number of {what}"
                return exitFail
            | some n =>
                opts := if c == 'f' then { opts with skipFields := n }
                  else if c == 's' then { opts with skipChars := n }
                  else { opts with checkChars := some n }
            j := chars.length
        | _ =>
            reportError prog s!"invalid option -- '{c}'"
            IO.eprintln tryMsg
            return exitFail
      if consumedNext then i := i + 1
  if opts.count && opts.allRepeated then
    reportError prog "printing all duplicated lines and repeat counts is meaningless"
    IO.eprintln tryMsg
    return exitFail
  if opts.files.length > 2 then
    reportError prog s!"extra operand '{opts.files.getD 2 ""}'"
    IO.eprintln tryMsg
    return exitFail
  let input := opts.files.head?.getD "-"
  try
    let data ← readOperandBytes input
    let unicode ← unicodeLocale
    let output := renderGroups { opts with unicode } (splitRecords data opts.zero)
    match (opts.files[1]? : Option String) with
    | some path => IO.FS.writeBinFile path output
    | none => writeStdout output
    return exitOk
  catch e =>
    if isBrokenPipe e then return exitOk
    reportFileError prog input e
    return exitFail

/-- Standalone entry point for `uniq`. -/
abbrev UniqApplet := AppletTag "uniq" runUniq

end Lutils
