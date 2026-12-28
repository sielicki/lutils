-- SPDX-License-Identifier: Apache-2.0
/- Cut utility implementation (subset: single-byte delimiters; `-n` accepted
and ignored). -/
import Lutils.Shared.Ascii
import Lutils.Shared.Common
import Lutils.Shared.Locale

namespace Lutils

private inductive CutMode where
  | bytes | chars | fields

/-- A 1-based inclusive range; `none` as the end means "to the end". -/
private abbrev CutRange := Nat × Option Nat

private def numberedMsg (fields : Bool) : String :=
  if fields then "fields are numbered from 1"
  else "byte/character positions are numbered from 1"

private def valueMsg (fields : Bool) (item : String) : String :=
  if fields then s!"invalid field value '{item}'"
  else s!"invalid byte/character position '{item}'"

private def rangeMsg (fields : Bool) : String :=
  if fields then "invalid field range" else "invalid byte or character range"

/-- Parse a `cut` list such as `1,3-5,7-`, with GNU's error wording. -/
def parseCutList (fields : Bool) (spec : String) : Except String (List CutRange) := do
  let mut ranges : List CutRange := []
  for item in spec.splitOn "," do
    if item.isEmpty then
      throw (numberedMsg fields)
    else if item == "-" then
      throw "invalid range with no endpoint: -"
    else if item.startsWith "-" then
      let rest := (item.drop 1).toString
      match rest.toNat? with
      | none => throw (valueMsg fields item)
      | some 0 => throw (numberedMsg fields)
      | some m => ranges := (1, some m) :: ranges
    else
      match item.splitOn "-" with
      | [single] =>
          match single.toNat? with
          | none => throw (valueMsg fields item)
          | some 0 => throw (numberedMsg fields)
          | some n => ranges := (n, some n) :: ranges
      | [lo, hi] =>
          match lo.toNat? with
          | none => throw (valueMsg fields item)
          | some 0 => throw (numberedMsg fields)
          | some n =>
              if hi.isEmpty then
                ranges := (n, none) :: ranges
              else
                match hi.toNat? with
                | none => throw (valueMsg fields item)
                | some 0 => throw (numberedMsg fields)
                | some m =>
                    if m < n then throw "invalid decreasing range"
                    ranges := (n, some m) :: ranges
      | _ => throw (rangeMsg fields)
  return ranges.reverse

/-- Whether the 1-based position `i` is selected by any range. -/
def cutSelected (ranges : List CutRange) (i : Nat) : Bool :=
  ranges.any fun (lo, hi) => lo ≤ i && (match hi with | some h => i ≤ h | none => true)

theorem cutSelected_single (n : Nat) : cutSelected [(n, some n)] n = true := by
  simp [cutSelected]

/-- Select bytes, characters or fields in input order, numbering each record from one. -/
def cutUnits (ranges : List CutRange) (complement : Bool) (units : List α) : List α :=
  (units.zipIdx 1).filterMap fun (unit, i) =>
    if cutSelected ranges i ≠ complement then some unit else none

/-- Overlapping or reordered ranges cannot duplicate or reorder input positions. -/
theorem cutUnits_sublist (ranges : List CutRange) (complement : Bool) (units : List α) :
    (cutUnits ranges complement units).Sublist units := by
  unfold cutUnits
  generalize 1 = start
  induction units generalizing start with
  | nil => exact .slnil
  | cons x xs ih =>
    simp only [List.zipIdx_cons, List.filterMap_cons]
    by_cases h : cutSelected ranges start ≠ complement
    · rw [ite_eq_left h]
      exact .cons_cons x (ih (start + 1))
    · rw [ite_eq_right h]
      exact .cons x (ih (start + 1))

theorem cutUnits_length_add_complement (ranges : List CutRange) (units : List α) :
    (cutUnits ranges false units).length + (cutUnits ranges true units).length = units.length := by
  unfold cutUnits
  generalize 1 = start
  induction units generalizing start with
  | nil => rfl
  | cons x xs ih =>
    specialize ih (start + 1)
    simp only [List.zipIdx_cons, List.filterMap_cons]
    cases cutSelected ranges start <;> simp at ih ⊢ <;> omega

/-- Merge overlapping intervals but keep adjacent ones distinct. For the complement,
emit gaps between covered positions instead. The result is shared by all records. -/
private def selectedRanges (ranges : List CutRange) (complement : Bool) : List CutRange := Id.run do
  let mut result : List CutRange := []
  let mut covered := 0
  for (lo, hi) in ranges.mergeSort (fun a b => a.1 ≤ b.1) do
    if complement then
      if covered + 1 < lo then result := (covered + 1, some (lo - 1)) :: result
    else if lo ≤ covered then
      if let (first, _) :: rest := result then
        result := (first, hi.map (max covered)) :: rest
    else
      result := (lo, hi) :: result
    let some last := hi | return result.reverse
    covered := max covered last
  if complement then result := (covered + 1, none) :: result
  return result.reverse

/-- Skip up to `count` characters, treating each invalid UTF-8 byte as one unit. -/
private def skipChars (record : ByteArray) (start count : Nat) : Nat :=
  match count with
  | 0 => start
  | n + 1 =>
    if start < record.size then
      let width := ((record.utf8DecodeChar? start).map Char.utf8Size).getD 1
      skipChars record (start + width) n
    else start

private theorem skipChars_bounds (record : ByteArray) (start count : Nat) (h : start ≤ record.size) :
    start ≤ skipChars record start count ∧ skipChars record start count ≤ record.size := by
  induction count generalizing start with
  | zero => exact ⟨Nat.le_refl _, h⟩
  | succ n ih =>
    rw [skipChars]
    split
    next more =>
      have valid : start + ((record.utf8DecodeChar? start).map Char.utf8Size).getD 1 ≤
          record.size := by
        cases hchar : record.utf8DecodeChar? start with
        | none => exact Nat.succ_le_of_lt more
        | some c => exact ByteArray.le_size_of_utf8DecodeChar?_eq_some hchar
      exact ⟨Nat.le_trans (Nat.le_add_right _ _) (ih _ valid).1, (ih _ valid).2⟩
    next => exact ⟨Nat.le_refl _, h⟩

/-- The input cursor has consumed positions through `covered`. Skip only
the positions strictly between that cursor and the next selected range. -/
private def gapBeforeRange (covered first : Nat) : Nat := first - 1 - covered

private def inclusiveWidth (first last : Nat) : Nat := last + 1 - first

private theorem rangeAdvance (covered first last : Nat)
    (next : covered < first) (ordered : first ≤ last) :
    covered + gapBeforeRange covered first + inclusiveWidth first last = last := by
  unfold gapBeforeRange inclusiveWidth
  omega

private def cutPositions (ranges : List CutRange) (chars : Bool) (joiner record : ByteArray) :
    ByteArray := Id.run do
  let skip (pos count : Nat) :=
    if chars then skipChars record pos count else min record.size (pos + count)
  let mut out := ByteArray.empty
  let mut offset := 0
  let mut covered := 0
  for (lo, hi) in ranges do
    let first := skip offset (gapBeforeRange covered lo)
    if first ≥ record.size then break
    let stop := match hi with
      | some last => skip first (inclusiveWidth lo last)
      | none => record.size
    if !out.isEmpty then out := out ++ joiner
    out := record.copySlice first out out.size (stop - first) false
    let some last := hi | break
    covered := last
    offset := stop
  return out

private def splitBytesOn (data : ByteArray) (delim : UInt8) : List ByteArray := Id.run do
  let mut parts : List ByteArray := []
  let mut current := ByteArray.empty
  for byte in data do
    if byte == delim then
      parts := current :: parts
      current := ByteArray.empty
    else
      current := current.push byte
  return (current :: parts).reverse

/-- Empty delimiter arguments designate a NUL byte on both input and output. -/
private def cutDelimiterBytes (value : String) : ByteArray :=
  if value.isEmpty then ByteArray.mk #[Ascii.Control.nul.byte] else value.toUTF8

/-- Only the input delimiter must be exactly one byte. -/
private def cutInputDelimiter? (value : String) : Option UInt8 :=
  let bytes := cutDelimiterBytes value
  if h : bytes.size = 1 then some bytes[0]'(by omega) else none

#guard cutInputDelimiter? "" == some 0 && cutInputDelimiter? ":" == some 58
#guard (cutInputDelimiter? "é").isNone && (cutInputDelimiter? "::").isNone
#guard cutDelimiterBytes "" == ByteArray.mk #[0] && cutDelimiterBytes "é" == "é".toUTF8

private structure CutOptions where
  mode : Option CutMode := none
  ranges : List CutRange := []
  delimiter : UInt8 := Ascii.Control.ht.byte
  outputDelimiter : Option ByteArray := none
  onlyDelimited : Bool := false
  complement : Bool := false
  zero : Bool := false
  files : List String := []

private def processRecord (opts : CutOptions) : ByteArray → Option ByteArray :=
  match opts.mode with
  | some .fields => fun record =>
      if !record.data.contains opts.delimiter then
        if opts.onlyDelimited then none else some record
      else
        let parts := splitBytesOn record opts.delimiter
        let joiner := opts.outputDelimiter.getD (ByteArray.mk #[opts.delimiter])
        match cutUnits opts.ranges opts.complement parts with
        | [] => some ByteArray.empty
        | first :: rest => some (rest.foldl (fun acc part => acc ++ joiner ++ part) first)
  | mode =>
      let chars := match mode with | some .chars => true | _ => false
      let ranges := selectedRanges opts.ranges opts.complement
      let joiner := opts.outputDelimiter.getD ByteArray.empty
      fun record => some (cutPositions ranges chars joiner record)

/-- Hold only the unfinished record between reads. A final nonempty fragment
receives the same terminator as a record read in full. -/
private def cutStream (opts : CutOptions) : ByteStreamTransducer ByteArray Unit :=
  let delim := if opts.zero then Ascii.Control.nul.byte else Ascii.Control.lf.byte
  let render := processRecord opts
  let emit (out line : ByteArray) := match render line with
    | some bytes => (out ++ bytes).push delim
    | none => out
  { initial := ByteArray.empty
    step := fun pending chunk => Id.run do
      let mut line := pending
      let mut out := ByteArray.empty
      for b in chunk do
        if b == delim then
          out := emit out line
          line := ByteArray.empty
        else line := line.push b
      return (line, out)
    finish := fun line => (if line.isEmpty then line else emit ByteArray.empty line, ()) }

#guard (parseCutList false "5-,2-3,3").toOption.bind (fun ranges =>
  processRecord { mode := some .bytes, ranges } (ByteArray.mk #[0, 255, 97, 98, 99])) ==
  some (ByteArray.mk #[255, 97, 99])
#guard processRecord { mode := some .chars, ranges := [(2, some 3)], complement := true }
  "aé中b".toUTF8 == some "ab".toUTF8
#guard processRecord
  { mode := some .fields, ranges := [(4, none), (2, some 3)], outputDelimiter := some "|".toUTF8 }
  "a\t\tc\t".toUTF8 == some "|c|".toUTF8
#guard
  let stream := cutStream { mode := some .bytes, ranges := [(2, some 2)], zero := true }
  let (pending, out) := stream.step stream.initial (ByteArray.mk #[97, 10, 0, 98, 99])
  out == ByteArray.mk #[10, 0] && (stream.finish pending).1 == ByteArray.mk #[99, 0]

#guard (parseCutList false "6-,3-4,1-3,2,5").toOption.bind (fun ranges =>
  processRecord { mode := some .bytes, ranges, outputDelimiter := some "::".toUTF8 }
    "abcdefgh".toUTF8) == some "abcd::e::fgh".toUTF8
#guard (parseCutList false "2-3,3-4,6").toOption.bind (fun ranges =>
  processRecord { mode := some .chars, ranges, complement := true, outputDelimiter := some "|".toUTF8 }
    "éabc中de".toUTF8) == some "é|中|e".toUTF8
#guard (let stream := cutStream
          { mode := some .chars
            ranges := [(1, some 1), (2, none)]
            outputDelimiter := some "|".toUTF8 }
        let (pending, first) := stream.step stream.initial (ByteArray.mk #[0xc3])
        let (last, second) := stream.step pending (ByteArray.mk #[0xa9, 97, 10, 255, 98])
        first.isEmpty && second == "é|a\n".toUTF8 &&
          (stream.finish last).1 == (ByteArray.mk #[255, 124, 98, 10]))

/-- `cut OPTION... [FILE]...`: print selected bytes, characters, or fields. -/
def runCut : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "cut OPTION... [FILE]..." args then
    return code
  let mut opts : CutOptions := {}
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
      let needValue : IO (Option String) := do
        match value with
        | some v => return some v
        | none =>
            match arr[i]? with
            | some v => return some v
            | none =>
                reportError prog s!"option '{name}' requires an argument"
                IO.eprintln tryMsg
                return none
      match name with
      | "--bytes" | "--characters" | "--fields" =>
          match ← needValue with
          | none => return exitFail
          | some spec =>
              if value.isNone then i := i + 1
              if opts.mode.isSome then
                reportError prog "only one list may be specified"
                IO.eprintln tryMsg
                return exitFail
              let fields := name == "--fields"
              match parseCutList fields spec with
              | .error msg =>
                  reportError prog msg
                  IO.eprintln tryMsg
                  return exitFail
              | .ok ranges =>
                  let mode := if name == "--bytes" then CutMode.bytes
                    else if fields then CutMode.fields else CutMode.chars
                  opts := { opts with mode := some mode, ranges := ranges }
      | "--delimiter" =>
          match ← needValue with
          | none => return exitFail
          | some v =>
              if value.isNone then i := i + 1
              if let some delimiter := cutInputDelimiter? v then
                opts := { opts with delimiter }
              else
                reportError prog "the delimiter must be a single character"
                IO.eprintln tryMsg
                return exitFail
      | "--output-delimiter" =>
          match ← needValue with
          | none => return exitFail
          | some v =>
              if value.isNone then i := i + 1
              opts := { opts with outputDelimiter := some (cutDelimiterBytes v) }
      | "--only-delimited" => opts := { opts with onlyDelimited := true }
      | "--complement" => opts := { opts with complement := true }
      | "--zero-terminated" => opts := { opts with zero := true }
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
        | 's' => opts := { opts with onlyDelimited := true }
        | 'n' => pure ()
        | 'z' => opts := { opts with zero := true }
        | 'b' | 'c' | 'f' | 'd' =>
            let rest := String.ofList (chars.drop j)
            let value ←
              if !rest.isEmpty then pure rest
              else match arr[i]? with
                | some v => consumedNext := true; pure v
                | none =>
                    reportError prog s!"option requires an argument -- '{c}'"
                    IO.eprintln tryMsg
                    return exitFail
            if c == 'd' then
              if let some delimiter := cutInputDelimiter? value then
                opts := { opts with delimiter }
              else
                reportError prog "the delimiter must be a single character"
                IO.eprintln tryMsg
                return exitFail
            else
              if opts.mode.isSome then
                reportError prog "only one list may be specified"
                IO.eprintln tryMsg
                return exitFail
              let fields := c == 'f'
              match parseCutList fields value with
              | .error msg =>
                  reportError prog msg
                  IO.eprintln tryMsg
                  return exitFail
              | .ok ranges =>
                  let mode := if c == 'b' then CutMode.bytes
                    else if fields then CutMode.fields else CutMode.chars
                  opts := { opts with mode := some mode, ranges := ranges }
            j := chars.length
        | _ =>
            reportError prog s!"invalid option -- '{c}'"
            IO.eprintln tryMsg
            return exitFail
      if consumedNext then i := i + 1
  if opts.mode.isNone then
    reportError prog "you must specify a list of bytes, characters, or fields"
    IO.eprintln tryMsg
    return exitFail
  if let some .chars := opts.mode then
    unless ← unicodeLocale do opts := { opts with mode := some .bytes }
  let stream := cutStream opts
  let mut status := exitOk
  for file in operandsOrStdin opts.files do
    try
      runByteStream file .sixtyFourKiB stream
    catch e =>
      if isBrokenPipe e then return exitOk
      reportFileError prog file e
      status := exitFail
  return status

/-- Standalone entry point for `cut`. -/
abbrev CutApplet := AppletTag "cut" runCut

end Lutils
