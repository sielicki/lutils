-- SPDX-License-Identifier: Apache-2.0
/- Bytewise whole-line and field sorting in the C locale. -/
import Lutils.Shared.Ascii
import Lutils.Shared.Common
import Lutils.Shared.PathQuote
import Lutils.Sort.Compare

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
  unless flags.all (fun c => "bdfghiMnrV".toList.contains c) do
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
  return { start, stop, modifiers }

private inductive SortParseError where
  | usage (message : String)
  | input (message : String)
  | invalidCheck (value : String)
  | invalidSort (value : String)
  | incompatible (flags : String)

private def sortSeparator (raw : String) : Except SortParseError UInt8 :=
  if raw == "\\0" then .ok Ascii.Control.nul.byte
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
  human : Bool := false
  general : Bool := false
  versionSort : Bool := false
  month : Bool := false
  stable : Bool := false
  check : Bool := false
  checkQuiet : Bool := false
  zero : Bool := false
  output : Option String := none
  separator : Option UInt8 := none
  keys : List KeySpec := []
  filesFrom : Option String := none
  files : List String := []

private def addSortKey (opts : SortOptions) (value : String) : Except SortParseError SortOptions :=
  match parseSortKey value with
  | .ok key => .ok { opts with keys := opts.keys ++ [key] }
  | .error msg => .error (.usage msg)

-- In NUL-delimited records a newline is a blank, including under `-d`.
private def isBlankByte (b : UInt8) : Bool :=
  b == ' '.toNat.toUInt8 || b == Ascii.Control.ht.byte || b == Ascii.Control.lf.byte

/-- The whole-line key after the `-b`, `-d`, `-i`, and `-f` transforms.
Lines are byte strings throughout: `sort` must neither decode nor alter
input bytes it does not understand. -/
def sortKey (opts : SortOptions) (line : ByteArray) : List UInt8 := Id.run do
  let mut bytes := line.toList
  if opts.ignoreLeadingBlanks then
    bytes := bytes.dropWhile isBlankByte
  if opts.dictionaryOrder then
    bytes := bytes.filter (fun b => Ascii.isAlpha b || Ascii.isDigit b || isBlankByte b)
  else if opts.ignoreNonprinting then
    bytes := bytes.filter Ascii.isPrintable
  if opts.ignoreCase then
    bytes := bytes.map Ascii.toUpper
  return bytes

/-- A leading decimal plus the first byte following it, used for human units. -/
private structure NumParts where
  negative : Bool
  intPart : List UInt8
  fracPart : List UInt8
  suffix : Option UInt8

private def parseNumeric (line : List UInt8) : NumParts :=
  let bytes := line.dropWhile isBlankByte
  let negative := bytes.head? == some '-'.toNat.toUInt8
  let (whole, rest) := (if negative then bytes.tail else bytes).span Ascii.isDigit
  let (frac, tail) :=
    if rest.head? == some '.'.toNat.toUInt8 then rest.tail.span Ascii.isDigit else ([], rest)
  ⟨negative, whole, frac, tail.head?⟩

private def decimalZero : UInt8 := '0'.toNat.toUInt8

private def numSign (n : NumParts) : Int :=
  if n.intPart.all (· == decimalZero) && n.fracPart.all (· == decimalZero) then 0
  else if n.negative then -1 else 1

private def compareMagnitude (a b : NumParts) : Ordering :=
  let ai := a.intPart.dropWhile (· == decimalZero)
  let bi := b.intPart.dropWhile (· == decimalZero)
  if ai.length != bi.length then
    if ai.length < bi.length then .lt else .gt
  else if ai != bi then
    compare ai bi
  else
    let width := max a.fracPart.length b.fracPart.length
    let pad := fun (digits : List UInt8) =>
      digits ++ List.replicate (width - digits.length) decimalZero
    compare (pad a.fracPart) (pad b.fracPart)

private def compareNumbers (na nb : NumParts) : Ordering :=
  let (sa, sb) := (numSign na, numSign nb)
  if sa != sb then
    if sa < sb then .lt else .gt
  else if sa == 0 then
    .eq
  else
    let mag := compareMagnitude na nb
    if sa < 0 then mag.swap else mag

/-- Numerical comparison of the leading numbers of two lines. -/
def compareNumeric (a b : ByteArray) : Ordering :=
  compareNumbers (parseNumeric a.toList) (parseNumeric b.toList)

/-- Unit order precedes magnitude. Zero has no unit and negative numbers
reverse the unit order. Only kilo accepts both cases without `-f`. -/
private def unitOrder (n : NumParts) : Int :=
  match n.suffix with
  | none => 0
  | some unit =>
    let units := "KMGTPEZYRQ".toUTF8.toList
    let i := units.idxOf (if unit == 'k'.toNat.toUInt8 then 'K'.toNat.toUInt8 else unit)
    if i == units.length then 0 else numSign n * Int.ofNat (i + 1)

private def compareHuman (a b : List UInt8) : Ordering :=
  let x := parseNumeric a
  let y := parseNumeric b
  let order := compare (unitOrder x) (unitOrder y)
  if order == .eq then compareNumbers x y else order

private def monthNames : List String :=
  ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

/-- In the C locale, an unknown abbreviation sorts before January. -/
private def monthRank (line : ByteArray) : Nat := Id.run do
  let mut name := ""
  for byte in line do
    if name.isEmpty && isBlankByte byte then continue
    name := name.push (Char.ofNat (Ascii.toUpper byte).toNat)
    if name.length == 3 then break
  let index := monthNames.idxOf name
  return if index == monthNames.length then 0 else index + 1

private def comparePart (opts : SortOptions) (a b : ByteArray) : Ordering :=
  if opts.numeric then compareNumeric a b
  else if opts.general then SortOrder.general a b
  else if opts.human then compareHuman (sortKey opts a) (sortKey opts b)
  else if opts.versionSort then SortOrder.version (sortKey opts a) (sortKey opts b)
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
private def keyOrder (opts : SortOptions) (key : KeySpec) : SortOptions :=
  let flags := key.modifiers
  if flags.isEmpty then { opts with ignoreLeadingBlanks := false }
  else {
    reverse := flags.contains 'r'
    numeric := flags.contains 'n'
    human := flags.contains 'h'
    general := flags.contains 'g'
    versionSort := flags.contains 'V'
    month := flags.contains 'M'
    dictionaryOrder := flags.contains 'd'
    ignoreCase := flags.contains 'f'
    ignoreNonprinting := flags.contains 'i'
  }

private def keyCompare (opts : SortOptions) (a b : ByteArray) : Ordering := Id.run do
  if opts.keys.isEmpty then
    let result := comparePart opts a b
    return if opts.reverse then result.swap else result
  for key in opts.keys do
    let order := keyOrder opts key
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

private def recordDelimiter (zero : Bool) : UInt8 :=
  if zero then Ascii.Control.nul.byte else Ascii.Control.lf.byte

private def splitSortRecords (data : ByteArray) (zero : Bool) : List ByteArray := Id.run do
  let delim := recordDelimiter zero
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

private def setSortType (opts : SortOptions) (mode : String) : Except SortParseError SortOptions :=
  match mode with
  | "numeric" => .ok { opts with numeric := true }
  | "month" => .ok { opts with month := true }
  | "general-numeric" => .ok { opts with general := true }
  | "human-numeric" => .ok { opts with human := true }
  | "version" => .ok { opts with versionSort := true }
  | "random" => .error (.usage "option '--random-sort' is not yet implemented in lutils")
  | _ => .error (.invalidSort mode)

/-- Check each effective key separately. Version order accepts filtered
input, while numeric and month order exclude filtering. -/
private def validateOrder (o : SortOptions) : Except SortParseError Unit := do
  let filtered := o.dictionaryOrder || o.ignoreNonprinting
  let modes := [o.numeric, o.general, o.human, o.month, o.versionSort || filtered]
  if modes.count true > 1 then
    let flags := [('d', o.dictionaryOrder), ('f', o.ignoreCase), ('g', o.general),
      ('h', o.human), ('i', o.ignoreNonprinting && !o.dictionaryOrder),
      ('M', o.month), ('n', o.numeric), ('V', o.versionSort)]
    throw (.incompatible (String.ofList ((flags.filter (·.2)).map (·.1))))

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
      | "--numeric-sort" | "--month-sort" | "--version-sort"
      | "--general-numeric-sort" | "--human-numeric-sort" =>
          if value.isSome then throw (.usage s!"option '{name}' doesn't allow an argument")
          opts ← setSortType opts ((name.drop 2).dropEnd "-sort".length).copy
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
      | "--output" | "--field-separator" | "--key" | "--sort" | "--files0-from" =>
          let value ← match value with
            | some v => pure v
            | none =>
                let v :: rest := remaining | throw (.usage s!"option '{name}' requires an argument")
                remaining := rest
                pure v
          if name == "--sort" then
            opts ← setSortType opts value
          else if name == "--files0-from" then
            opts := { opts with filesFrom := some value }
          else if name == "--output" then
            opts := { opts with output := some value }
          else if name == "--field-separator" then
            opts := { opts with separator := some (← sortSeparator value) }
          else
            opts ← addSortKey opts value
      | "--random-sort" =>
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
        | 'g' => opts := { opts with general := true }
        | 'h' => opts := { opts with human := true }
        | 'V' => opts := { opts with versionSort := true }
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
        | 'R' =>
            throw (.usage s!"option '-{c}' is not yet implemented in lutils")
        | _ => throw (.usage s!"invalid option -- '{c}'")
  return opts

private def validateSortOptions (opts : SortOptions) : Except SortParseError SortOptions := do
  if opts.keys.isEmpty then validateOrder opts
  else
    for key in opts.keys do validateOrder (keyOrder opts key)
  return opts

private def displayPath (path : String) (unicode : Bool) : String :=
  if !path.isEmpty && path.toList.all (fun c => c.isAlphanum || "/._+-".contains c) then path
  else shellQuotePath path unicode

/-- Validate every name before opening any data file. A final NUL is optional.
An empty list must never fall through to the implicit stdin operand. -/
private def listedFiles (source : String) (data : ByteArray) (unicode : Bool) :
    Except SortParseError (List String) := do
  if data.isEmpty then throw (.input s!"no input from {shellQuotePath source unicode}")
  let mut files : Array String := #[]
  for name in splitSortRecords data true do
    if name.isEmpty then
      throw (.input s!"{displayPath source unicode}:{files.size + 1}: invalid zero-length file name")
    let some path := String.fromUTF8? name |
      throw (.input s!"{displayPath source unicode}:{files.size + 1}: invalid UTF-8 file name")
    if path == "-" then
      throw (.input "when reading file names from standard input, no file name of '-' allowed")
    files := files.push path
  return files.toList

private def listedOptions (opts : SortOptions) (source : String) (data : ByteArray) (unicode : Bool) :
    Except SortParseError SortOptions := do
  let files ← listedFiles source data unicode
  let resolved ← validateSortOptions { opts with files }
  if opts.check then
    let flag := if opts.checkQuiet then "-C" else "-c"
    if let _ :: extra :: _ := files then
      throw (.input s!"extra operand {shellQuotePath extra unicode} not allowed with {flag}")
    if opts.output.isSome then throw (.incompatible (if opts.checkQuiet then "Co" else "co"))
  return resolved

private def readSortOptions (args : List String) : IO (Except SortParseError SortOptions) := do
  let opts ← match parseSortOptions args with
    | .ok opts => pure opts
    | .error err => return .error err
  let some source := opts.filesFrom | return validateSortOptions opts
  let unicode ← unicodeLocale
  if let extra :: _ := opts.files then
    return .error (.usage (s!"extra operand {shellQuotePath extra unicode}\n" ++
      "file operands cannot be combined with --files0-from"))
  let data ← try readOperandBytes source catch e =>
    if describeError e == "Is a directory" then
      return .error (.input s!"cannot read file names from {shellQuotePath source unicode}")
    return .error (.input s!"open failed: {displayPath source unicode}: {describeError e}")
  return listedOptions opts source data unicode

private def renderSorted (opts : SortOptions) (lines : List ByteArray) : ByteArray :=
  let delim := recordDelimiter opts.zero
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
#guard match parseSortOptions ["-iMn"] >>= validateSortOptions with
  | .error (.incompatible "iMn") => true
  | _ => false
#guard (parseSortOptions ["--version-sort=bad"]).toOption.isNone
#guard (parseSortOptions ["-k2g,2h"] >>= validateSortOptions).toOption.isNone
#guard (parseSortOptions ["--sort=unknown"]).toOption.isNone
#guard (parseSortOptions ["-k2,2Vx"]).toOption.isNone
#guard renderSorted { human := true, unique := true }
    ["1M".toUTF8, "12K".toUTF8, "2".toUTF8, "01M".toUTF8, "-3K".toUTF8] ==
  "-3K\n2\n12K\n1M\n".toUTF8
#guard (listedFiles "names" "a\nb\x00-z\x00a\nb".toUTF8 false).toOption ==
  some ["a\nb", "-z", "a\nb"]
#guard (listedFiles "names" ByteArray.empty false).toOption.isNone
#guard (listedFiles "names" "-\x00".toUTF8 false).toOption.isNone
#guard (listedFiles "names" (ByteArray.mk #[255, 0]) false).toOption.isNone
#guard match listedFiles "names" "a\x00\x00".toUTF8 false with
  | .error (.input msg) => msg == "names:2: invalid zero-length file name"
  | _ => false
#guard sortKey { dictionaryOrder := true } "a!\nb".toUTF8 == "a\nb".toUTF8.toList
#guard sortKey { ignoreNonprinting := true } (ByteArray.mk #[31, 32, 126, 127, 128]) == [32, 126]
#guard sortKey { ignoreCase := true } (ByteArray.mk #[96, 97, 122, 123, 255]) == [96, 65, 90, 123, 255]
#guard sortKey { ignoreLeadingBlanks := true } " \t\n\rA".toUTF8 == "\rA".toUTF8.toList
#guard compareNumeric "-01.20".toUTF8 "-1.2".toUTF8 == .eq

/-- `sort [OPTION]... [FILE]...`: sort lines of the concatenated inputs.
Failure exits with status 2, as GNU `sort` does. A failed `-c` check is 1. -/
def runSort : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "sort [OPTION]... [FILE]..." args then
    return code
  let tryMsg := s!"Try '{prog} --help' for more information."
  let opts ← match ← readSortOptions args with
    | .ok opts => pure opts
    | .error (.input msg) =>
      reportError prog msg
      return exitUsage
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
    | .error (.invalidSort bad) =>
      reportError prog s!"invalid argument '{bad}' for '--sort'"
      IO.eprintln "Valid arguments are:"
      for mode in ["general-numeric", "human-numeric", "month", "numeric", "random", "version"] do
        IO.eprintln s!"  - '{mode}'"
      IO.eprintln tryMsg
      return exitFail
    | .error (.incompatible flags) =>
      reportError prog s!"options '-{flags}' are incompatible"
      return exitUsage
  -- Read every input first, so `-o` may name an input file.
  let mut reversed : List (String × List ByteArray) := []
  for file in operandsOrStdin opts.files do
    try
      let data ← readOperandBytes file
      reversed := (file, splitSortRecords data opts.zero) :: reversed
    catch e =>
      reportError prog s!"cannot read: {displayPath file (← unicodeLocale)}: {describeError e}"
      return exitUsage
  let inputs := reversed.reverse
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
