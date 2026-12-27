-- SPDX-License-Identifier: Apache-2.0
/- Bytewise whole-line and field sorting in the C locale. -/
import Lutils.Shared.Common

namespace Lutils

private structure KeyPosition where
  field : Nat
  charPos : Nat
  flags : List Char

private structure KeySpec where
  start : KeyPosition
  stop : Option KeyPosition
  modifiers : List Char

private def parsePosition (raw : String) (ending : Bool) : Except String KeyPosition := do
  let (number, flags) := raw.toList.span fun c => c.isDigit || c == '.'
  unless flags.all (fun c => "bdfiMnr".toList.contains c) do
    throw s!"invalid key modifiers in '{raw}'"
  let (field, charPos) ← match (String.ofList number).splitOn "." with
    | [f] => pure (f.toNat?, some (if ending then 0 else 1))
    | [f, c] => pure (f.toNat?, c.toNat?)
    | _ => throw s!"invalid key position '{raw}'"
  let some field := field | throw s!"invalid field in '{raw}'"
  let some charPos := charPos | throw s!"invalid character in '{raw}'"
  if field == 0 || (!ending && charPos == 0) then throw "fields and characters start at 1"
  return { field, charPos, flags }

private def parseSortKey (raw : String) : Except String KeySpec := do
  let first :: more := raw.splitOn "," | throw "empty key"
  let start ← parsePosition first false
  let stop ← match more with
    | [] => pure none
    | [b] => some <$> parsePosition b true
    | _ => throw s!"invalid key '{raw}'"
  let modifiers := start.flags ++ (stop.map (·.flags)).getD []
  if modifiers.contains 'M' && modifiers.any (fun c => "din".toList.contains c) then
    throw "incompatible key options"
  return { start, stop, modifiers }

private inductive SortParseError where
  | usage (message : String)
  | invalidCheck (value : String)
  | incompatible (flags : String)

private def sortSeparator (raw : String) : Except SortParseError UInt8 :=
  if raw == "\\0" then .ok 0
  else if raw.utf8ByteSize == 1 then .ok (raw.toUTF8.data.getD 0 0)
  else .error (.usage "expected a single-byte separator")

private structure SortOptions where
  reverse : Bool := false
  unique : Bool := false
  ignoreCase : Bool := false
  ignoreLeadingBlanks : Bool := false
  ignoreNonprinting : Bool := false
  dictionaryOrder : Bool := false
  numeric : Bool := false
  month : Bool := false
  stable : Bool := false
  check : Bool := false
  checkQuiet : Bool := false
  zero : Bool := false
  output : Option String := none
  separator : Option UInt8 := none
  keys : List KeySpec := []
  files : List String := []

private def addSortKey (opts : SortOptions) (value : String) : Except SortParseError SortOptions :=
  match parseSortKey value with
  | .ok key => .ok { opts with keys := opts.keys ++ [key] }
  | .error msg => .error (.usage msg)

private def isBlankByte (b : UInt8) : Bool := b == 32 || b == 9

private def isDigitByte (b : UInt8) : Bool := 48 ≤ b && b ≤ 57

private def isPrintableByte (b : UInt8) : Bool := 32 ≤ b && b ≤ 126

private def isAlnumByte (b : UInt8) : Bool :=
  isDigitByte b || (97 ≤ b && b ≤ 122) || (65 ≤ b && b ≤ 90)

private def toUpperByte (b : UInt8) : UInt8 :=
  if 97 ≤ b && b ≤ 122 then b - 32 else b

/-- The whole-line key after the `-b`, `-d`, `-i`, and `-f` transforms.
Lines are byte strings throughout: `sort` must neither decode nor alter
input bytes it does not understand. -/
def sortKey (opts : SortOptions) (line : ByteArray) : List UInt8 := Id.run do
  let mut bytes := line.toList
  if opts.ignoreLeadingBlanks then
    bytes := bytes.dropWhile isBlankByte
  if opts.dictionaryOrder then
    bytes := bytes.filter (fun b => isAlnumByte b || isBlankByte b)
  if opts.ignoreNonprinting then
    bytes := bytes.filter isPrintableByte
  if opts.ignoreCase then
    bytes := bytes.map toUpperByte
  return bytes

/-- A leading number as `sort -n` sees it: sign, integer digits, fraction. -/
private structure NumParts where
  negative : Bool
  intPart : List UInt8
  fracPart : List UInt8

private def parseNumeric (line : ByteArray) : NumParts := Id.run do
  let mut bytes := line.toList.dropWhile isBlankByte
  let mut negative := false
  if bytes.head? == some 45 then
    negative := true
    bytes := bytes.tail
  let intDigits := bytes.takeWhile isDigitByte
  bytes := bytes.drop intDigits.length
  let mut fracDigits : List UInt8 := []
  if bytes.head? == some 46 then
    fracDigits := bytes.tail.takeWhile isDigitByte
  return ⟨negative, intDigits, fracDigits⟩

private def numSign (n : NumParts) : Int :=
  if (n.intPart.all (· == 48)) && (n.fracPart.all (· == 48)) then 0
  else if n.negative then -1 else 1

private def compareMagnitude (a b : NumParts) : Ordering :=
  let ai := a.intPart.dropWhile (· == 48)
  let bi := b.intPart.dropWhile (· == 48)
  if ai.length != bi.length then
    if ai.length < bi.length then .lt else .gt
  else if ai != bi then
    compare ai bi
  else
    let width := max a.fracPart.length b.fracPart.length
    let af := a.fracPart ++ List.replicate (width - a.fracPart.length) 48
    let bf := b.fracPart ++ List.replicate (width - b.fracPart.length) 48
    compare af bf

/-- Numerical comparison of the leading numbers of two lines. -/
def compareNumeric (a b : ByteArray) : Ordering :=
  let na := parseNumeric a
  let nb := parseNumeric b
  let (sa, sb) := (numSign na, numSign nb)
  if sa != sb then
    if sa < sb then .lt else .gt
  else if sa == 0 then
    .eq
  else
    let mag := compareMagnitude na nb
    if sa < 0 then mag.swap else mag

private def monthNames : List String :=
  ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

/-- In the C locale, an unknown abbreviation sorts before January. -/
private def monthRank (line : ByteArray) : Nat := Id.run do
  let mut name := ""
  for byte in line do
    if name.isEmpty && isBlankByte byte then continue
    name := name.push (Char.ofNat (toUpperByte byte).toNat)
    if name.length == 3 then break
  let index := monthNames.idxOf name
  return if index == monthNames.length then 0 else index + 1

private def comparePart (opts : SortOptions) (a b : ByteArray) : Ordering :=
  if opts.numeric then compareNumeric a b
  else if opts.month then compare (monthRank a) (monthRank b)
  else compare (sortKey opts a) (sortKey opts b)

/-- An explicit separator allows empty fields. Otherwise the blanks
preceding a word belong to that word's field. -/
private def fieldBounds (line : ByteArray) (sep : Option UInt8) (field : Nat) :
    Nat × Nat := Id.run do
  let mut start := 0
  let mut stop := 0
  for n in [:field] do
    if start >= line.size then return (line.size, line.size)
    stop := start
    if let some delim := sep then
      while stop < line.size && line[stop]! != delim do stop := stop + 1
    else
      while stop < line.size && isBlankByte line[stop]! do stop := stop + 1
      while stop < line.size && !isBlankByte line[stop]! do stop := stop + 1
    if n + 1 == field then return (start, stop)
    start := if sep.isSome then stop + 1 else stop
  return (line.size, line.size)

private def fieldKey (opts : SortOptions) (key : KeySpec) (line : ByteArray) :
    ByteArray := Id.run do
  let boundary (pos : KeyPosition) (ending : Bool) : Nat := Id.run do
    let (beginAt, endAt) := fieldBounds line opts.separator pos.field
    if pos.charPos == 0 then return endAt
    let mut i := beginAt
    if pos.flags.contains 'b' || (key.modifiers.isEmpty && opts.ignoreLeadingBlanks) then
      while i < endAt && isBlankByte line[i]! do i := i + 1
    return min line.size (i + pos.charPos - (if ending then 0 else 1))
  let start := boundary key.start false
  let stop := (key.stop.map fun p => boundary p true).getD line.size
  return line.extract start (max start stop)

/-- A key with its own ordering modifiers overrides the global ordering.
Blank skipping was already applied to each key boundary. -/
private def keyCompare (opts : SortOptions) (a b : ByteArray) : Ordering := Id.run do
  if opts.keys.isEmpty then
    let result := comparePart opts a b
    return if opts.reverse then result.swap else result
  for key in opts.keys do
    let flags := key.modifiers
    let order : SortOptions := if flags.isEmpty then
      { opts with ignoreLeadingBlanks := false }
    else {
      reverse := flags.contains 'r'
      numeric := flags.contains 'n'
      month := flags.contains 'M'
      dictionaryOrder := flags.contains 'd'
      ignoreCase := flags.contains 'f'
      ignoreNonprinting := flags.contains 'i'
    }
    let result := comparePart order (fieldKey opts key a) (fieldKey opts key b)
    if result != .eq then return if order.reverse then result.swap else result
  return .eq

/-- Stable and unique sorts omit the last-resort whole-line comparison. -/
def sortCompare (opts : SortOptions) (a b : ByteArray) : Ordering :=
  let keyed := keyCompare opts a b
  if keyed != .eq || opts.stable || opts.unique then keyed
  else if opts.reverse then compare b.toList a.toList else compare a.toList b.toList

/-- Sort lines with a stable merge sort under `sortCompare`. -/
def sortedLines (opts : SortOptions) (lines : List ByteArray) : List ByteArray :=
  lines.mergeSort (fun a b => sortCompare opts a b != .gt)

/-- In unique mode the keys must increase strictly, even for different raw lines. -/
private def inSortOrder (opts : SortOptions) (a b : ByteArray) : Bool :=
  if opts.unique then keyCompare opts a b == .lt else sortCompare opts a b != .gt

private theorem inSortOrder_iff (opts : SortOptions) (a b : ByteArray) :
    inSortOrder opts a b = true ↔
      sortCompare opts a b ≠ .gt ∧ (opts.unique → keyCompare opts a b ≠ .eq) := by
  cases hu : opts.unique with
  | false => simp [inSortOrder, hu]
  | true =>
    cases hk : keyCompare opts a b <;> simp [inSortOrder, sortCompare, hu, hk]

/-- Report the first offending record and its one-based line number. -/
private def firstDisorder (opts : SortOptions) (lines : List ByteArray) (lineNo : Nat := 2) :
    Option (Nat × ByteArray) :=
  match lines with
  | prev :: line :: rest =>
    if inSortOrder opts prev line then firstDisorder opts (line :: rest) (lineNo + 1)
    else some (lineNo, line)
  | _ => none

/-- Check mode accepts exactly the files ordered at every adjacent pair,
with no adjacent equal keys when `-u` is set. -/
private theorem firstDisorder_none_iff (opts : SortOptions) (lines : List ByteArray) (lineNo : Nat) :
    firstDisorder opts lines lineNo = none ↔ ∀ p ∈ lines.zip lines.tail,
      sortCompare opts p.1 p.2 ≠ .gt ∧ (opts.unique → keyCompare opts p.1 p.2 ≠ .eq) := by
  simp only [← inSortOrder_iff]
  induction lines generalizing lineNo with
  | nil => simp [firstDisorder]
  | cons prev lines ih =>
    cases lines with
    | nil => simp [firstDisorder]
    | cons line rest =>
      cases h : inSortOrder opts prev line <;> simp [firstDisorder, h, ih]

private def uniquified (opts : SortOptions) (lines : List ByteArray) :
    List ByteArray :=
  (lines.foldl (fun kept line =>
    match kept with
    | last :: _ => if keyCompare opts last line == .eq then kept else line :: kept
    | [] => [line]) []).reverse

private def splitSortRecords (data : ByteArray) (zero : Bool) : List ByteArray := Id.run do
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

private def parseSortOptions (args : List String) : Except SortParseError SortOptions := do
  let mut opts : SortOptions := {}
  let mut remaining := args
  repeat
    let arg :: tail := remaining | break
    remaining := tail
    if arg == "--" then
      opts := { opts with files := opts.files ++ remaining }
      break
    else if arg == "-" || !arg.startsWith "-" then
      opts := { opts with files := opts.files ++ [arg] }
    else if arg.startsWith "--" then
      let (name, value) := match arg.splitOn "=" with
        | n :: rest => (n, if rest.isEmpty then none else some ("=".intercalate rest))
        | [] => (arg, none)
      match name with
      | "--reverse" => opts := { opts with reverse := true }
      | "--unique" => opts := { opts with unique := true }
      | "--ignore-case" => opts := { opts with ignoreCase := true }
      | "--ignore-leading-blanks" => opts := { opts with ignoreLeadingBlanks := true }
      | "--ignore-nonprinting" => opts := { opts with ignoreNonprinting := true }
      | "--dictionary-order" => opts := { opts with dictionaryOrder := true }
      | "--numeric-sort" => opts := { opts with numeric := true }
      | "--month-sort" =>
          if value.isSome then
            throw (.usage "option '--month-sort' doesn't allow an argument")
          opts := { opts with month := true }
      | "--stable" => opts := { opts with stable := true }
      | "--zero-terminated" => opts := { opts with zero := true }
      | "--merge" => pure ()
      | "--check" =>
          match value with
          | none | some "diagnose-first" =>
              opts := { opts with check := true, checkQuiet := false }
          | some "quiet" | some "silent" =>
              opts := { opts with check := true, checkQuiet := true }
          | some bad => throw (.invalidCheck bad)
      | "--output" | "--field-separator" | "--key" =>
          let value ← match value with
            | some v => pure v
            | none =>
                let v :: rest := remaining | throw (.usage s!"option '{name}' requires an argument")
                remaining := rest
                pure v
          if name == "--output" then
            opts := { opts with output := some value }
          else if name == "--field-separator" then
            opts := { opts with separator := some (← sortSeparator value) }
          else
            opts ← addSortKey opts value
      | "--general-numeric-sort" | "--human-numeric-sort"
      | "--version-sort" | "--random-sort" =>
          throw (.usage s!"option '{name}' is not yet implemented in lutils")
      | _ => throw (.usage s!"unrecognized option '{arg}'")
    else
      let mut chars := (arg.drop 1).toString.toList
      repeat
        let c :: more := chars | break
        chars := more
        match c with
        | 'r' => opts := { opts with reverse := true }
        | 'u' => opts := { opts with unique := true }
        | 'f' => opts := { opts with ignoreCase := true }
        | 'b' => opts := { opts with ignoreLeadingBlanks := true }
        | 'i' => opts := { opts with ignoreNonprinting := true }
        | 'd' => opts := { opts with dictionaryOrder := true }
        | 'n' => opts := { opts with numeric := true }
        | 'M' => opts := { opts with month := true }
        | 's' => opts := { opts with stable := true }
        | 'z' => opts := { opts with zero := true }
        | 'm' => pure ()
        | 'c' => opts := { opts with check := true }
        | 'C' => opts := { opts with check := true, checkQuiet := true }
        | 'o' | 't' | 'k' =>
            let mut value := String.ofList more
            if more.isEmpty then
              let v :: rest := remaining | throw (.usage s!"option requires an argument -- '{c}'")
              remaining := rest
              value := v
            if c == 'o' then
              opts := { opts with output := some value }
            else if c == 't' then
              opts := { opts with separator := some (← sortSeparator value) }
            else
              opts ← addSortKey opts value
            break
        | 'g' | 'h' | 'V' | 'R' =>
            throw (.usage s!"option '-{c}' is not yet implemented in lutils")
        | _ => throw (.usage s!"invalid option -- '{c}'")
  if opts.month && (opts.numeric || opts.dictionaryOrder || opts.ignoreNonprinting) then
    let flags := (if opts.dictionaryOrder then "d" else "") ++
      (if opts.ignoreCase then "f" else "") ++
      (if opts.ignoreNonprinting && !opts.dictionaryOrder then "i" else "") ++
      "M" ++ (if opts.numeric then "n" else "")
    throw (.incompatible flags)
  return opts

private def renderSorted (opts : SortOptions) (lines : List ByteArray) : ByteArray :=
  let delim : UInt8 := if opts.zero then 0 else 10
  let sorted := sortedLines opts lines
  let result := if opts.unique then uniquified opts sorted else sorted
  result.foldl (fun (acc : ByteArray) line => (acc.fastAppend line).push delim) ByteArray.empty

#guard firstDisorder { numeric := true } ["1".toUTF8, "01".toUTF8] == some (2, "01".toUTF8)
#guard firstDisorder { numeric := true, stable := true } ["1".toUTF8, "01".toUTF8] == none
#guard match parseSortOptions ["-Cut:", "--key", "2,2n"] with
  | .ok opts => opts.check && opts.checkQuiet &&
    firstDisorder opts ["x:1".toUTF8, "a:02".toUTF8, "b:2".toUTF8, "c:0".toUTF8] ==
      some (3, "b:2".toUTF8)
  | .error _ => false
#guard match parseSortOptions ["-uz", "--field-separator=,", "-k1,1", "--", "-r"] with
  | .ok opts => opts.files == ["-r"] &&
    renderSorted opts ["b,z".toUTF8, "a,y".toUTF8, "b,a".toUTF8] == "a,y\x00b,z\x00".toUTF8
  | .error _ => false
#guard match parseSortOptions ["--check=wrong"] with
  | .error (.invalidCheck "wrong") => true
  | _ => false
#guard match parseSortOptions ["-iMn"] with
  | .error (.incompatible "iMn") => true
  | _ => false

/-- `sort [OPTION]... [FILE]...`: sort lines of the concatenated inputs.
Failure exits with status 2, as GNU `sort` does. A failed `-c` check is 1. -/
def runSort : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "sort [OPTION]... [FILE]..." args then
    return code
  let tryMsg := s!"Try '{prog} --help' for more information."
  let opts ← match parseSortOptions args with
    | .ok opts => pure opts
    | .error (.usage msg) =>
      reportError prog msg
      IO.eprintln tryMsg
      return exitUsage
    | .error (.invalidCheck bad) =>
      reportError prog s!"invalid argument '{bad}' for '--check'"
      IO.eprintln "Valid arguments are:"
      IO.eprintln "  - 'quiet', 'silent'"
      IO.eprintln "  - 'diagnose-first'"
      IO.eprintln tryMsg
      return exitFail
    | .error (.incompatible flags) =>
      reportError prog s!"options '-{flags}' are incompatible"
      return exitUsage
  -- Read every input first, so `-o` may name an input file.
  let mut inputs : List (String × List ByteArray) := []
  for file in operandsOrStdin opts.files do
    try
      let data ← readOperandBytes file
      inputs := inputs ++ [(file, splitSortRecords data opts.zero)]
    catch e =>
      reportError prog s!"cannot read: {file}: {describeError e}"
      return exitUsage
  if opts.check then
    for (file, lines) in inputs do
      if let some (lineNo, line) := firstDisorder opts lines then
        if !opts.checkQuiet then
          let stderr ← IO.getStderr
          stderr.write (s!"{prog}: {file}:{lineNo}: disorder: ".toUTF8 ++ line ++ "\n".toUTF8)
        return exitFail
    return exitOk
  let rendered := renderSorted opts (inputs.flatMap (·.2))
  try
    match opts.output with
    | some path => IO.FS.writeBinFile path rendered
    | none => writeStdout rendered
    return exitOk
  catch e =>
    if isBrokenPipe e then return exitOk
    reportError prog (describeError e)
    return exitUsage

/-- Standalone entry point for `sort`. -/
abbrev SortApplet := AppletTag "sort" runSort

end Lutils
