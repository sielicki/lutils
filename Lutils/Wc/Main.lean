-- SPDX-License-Identifier: Apache-2.0
/- Wc utility implementation. -/
import Lutils.Shared.Common
import Lutils.Shared.DelimitedReader
import Lutils.Shared.Locale
import Lutils.Shared.PathQuote
import Lutils.Shared.TabStops
import Lutils.Wc.ZeroWidth

namespace Lutils

/-- Counts for one input, in GNU print order (lines, words, chars, bytes, max). -/
structure WcCounts where
  lines : Nat := 0
  words : Nat := 0
  chars : Nat := 0
  bytes : Nat := 0
  maxLine : Nat := 0

/-- Output fields appear in this order, regardless of option order. -/
inductive WcColumn where
  | lines
  | words
  | chars
  | bytes
  | maxLine
  deriving BEq

def WcColumn.value (column : WcColumn) (counts : WcCounts) : Nat :=
  match column with
  | .lines => counts.lines
  | .words => counts.words
  | .chars => counts.chars
  | .bytes => counts.bytes
  | .maxLine => counts.maxLine

def wcLongColumn? : String → Option WcColumn
  | "--lines" => some .lines
  | "--words" => some .words
  | "--chars" => some .chars
  | "--bytes" => some .bytes
  | "--max-line-length" => some .maxLine
  | _ => none

def wcShortColumn? : Char → Option WcColumn
  | 'l' => some .lines
  | 'w' => some .words
  | 'm' => some .chars
  | 'c' => some .bytes
  | 'L' => some .maxLine
  | _ => none

private def wcTab : UInt8 := 9
private def wcLineFeed : UInt8 := 10
private def wcFormFeed : UInt8 := 12
private def wcCarriageReturn : UInt8 := 13
private def wcSpaceByte : UInt8 := 32
private def wcDelete : UInt8 := 0x7f
private def wcNoBreakSpace : UInt8 := 0xa0

/-- Count newlines directly over bytes, without building a list or decoding text. -/
private def wcNewlineStep (count : Nat) (byte : UInt8) : Nat :=
  if byte == wcLineFeed then count + 1 else count

def wcNewlineCount (data : ByteArray) : Nat :=
  data.data.foldl wcNewlineStep 0

private theorem wcCountFold (bytes : List UInt8) (start : Nat) :
    bytes.foldl wcNewlineStep start =
      start + bytes.count (10 : UInt8) := by
  induction bytes generalizing start with
  | nil => simp
  | cons byte rest ih =>
      by_cases h : byte = 10
      · simp [wcNewlineStep, wcLineFeed, h, ih]; omega
      · simp [wcNewlineStep, wcLineFeed, h, ih]

/-- The allocation-free fold counts exactly the newlines in the backing array. -/
theorem wcNewlineCount_eq_count (data : ByteArray) :
    wcNewlineCount data = data.data.toList.count (10 : UInt8) := by
  rw [wcNewlineCount, ← Array.foldl_toList]
  simpa using wcCountFold data.data.toList 0

/-- The counts needed when only `-l` and/or `-c` are requested. -/
def wcByteCounts (data : ByteArray) : WcCounts :=
  { lines := wcNewlineCount data, bytes := data.size }

def wcCounts (data : ByteArray) : WcCounts :=
  let text := decodeLossy data
  let (lines, _) := linesOf text
  { (wcByteCounts data) with
    words := (wordsOf text).length
    chars := text.length
    maxLine := lines.foldl (fun m l => max m l.length) 0 }

/-- The fast path agrees with the full path on every field it computes. -/
theorem wcByteCounts_lines_eq (data : ByteArray) :
    (wcByteCounts data).lines = (wcCounts data).lines := by
  rfl

theorem wcByteCounts_bytes_eq (data : ByteArray) :
    (wcByteCounts data).bytes = (wcCounts data).bytes := by
  rfl

theorem wcByteCounts_value_eq (data : ByteArray) (column : WcColumn)
    (h : column = .lines ∨ column = .bytes) :
    column.value (wcByteCounts data) = column.value (wcCounts data) := by
  rcases h with h | h <;> cases h <;> rfl

theorem wcByteCounts_columns_eq (data : ByteArray) (columns : List WcColumn)
    (h : ∀ column ∈ columns, column = .lines ∨ column = .bytes) :
    columns.map (·.value (wcByteCounts data)) =
      columns.map (·.value (wcCounts data)) := by
  apply List.map_congr_left
  intro column hc
  exact wcByteCounts_value_eq data column (h column hc)

/-- The byte-level counts needed by the common `wc` modes. -/
inductive WcScanMode where
  | bytes | lines | words | linesAndWords
  deriving BEq, DecidableEq

structure WcScanState where
  lines : Nat := 0
  words : Nat := 0
  bytes : Nat := 0
  inWord : Bool := false

/-- GNU's extra word separators are disabled when POSIXLY_CORRECT is set. -/
@[inline] private def wcSpace (byte : UInt8) (gnuSpaces : Bool) : Bool :=
  byte == wcSpaceByte || (gnuSpaces && byte == wcNoBreakSpace) ||
    (byte >= wcTab && byte <= wcCarriageReturn)

theorem wcSpace_exact (byte : UInt8) (gnuSpaces : Bool := true) :
    wcSpace byte gnuSpaces = (byte == 32 || (gnuSpaces && byte == 160) ||
      byte == 9 || byte == 10 || byte == 11 || byte == 12 || byte == 13) := by
  apply Bool.eq_iff_iff.mpr
  simp only [wcSpace, wcSpaceByte, wcNoBreakSpace, wcTab, wcCarriageReturn,
    Bool.or_eq_true, Bool.and_eq_true, decide_eq_true_eq,
    beq_iff_eq, ge_iff_le, UInt8.le_iff_toNat_le, ← UInt8.toNat_inj, UInt8.toNat_ofNat]
  cases gnuSpaces <;> simp <;> constructor <;> intro h <;> omega

/-- Scan one bounded input chunk. The mode is selected once per chunk. -/
def wcScanChunk (mode : WcScanMode) (state : WcScanState)
    (input : ByteArray) (gnuSpaces : Bool := true) : WcScanState := Id.run do
  let mut lines := state.lines
  let mut words := state.words
  let mut inWord := state.inWord
  match mode with
  | .bytes => pure ()
  | .lines =>
    for byte in input do
      if byte == wcLineFeed then lines := lines + 1
  | .words =>
    for byte in input do
      if wcSpace byte gnuSpaces then inWord := false
      else if !inWord then
        words := words + 1
        inWord := true
  | .linesAndWords =>
    for byte in input do
      if byte == wcLineFeed then lines := lines + 1
      if wcSpace byte gnuSpaces then inWord := false
      else if !inWord then
        words := words + 1
        inWord := true
  return { lines := lines, words := words, bytes := state.bytes + input.size, inWord := inWord }

theorem wcScanChunk_bytes (mode : WcScanMode) (state : WcScanState)
    (input : ByteArray) (gnuSpaces : Bool := true) :
    (wcScanChunk mode state input gnuSpaces).bytes = state.bytes + input.size := by
  cases mode <;> simp [wcScanChunk]

private def WcScanState.counts (state : WcScanState) : WcCounts :=
  { lines := state.lines, words := state.words, bytes := state.bytes }

private def wcScanFile (mode : WcScanMode) (file : String) (gnuSpaces : Bool) : IO WcCounts := do
  let transducer : ByteStreamTransducer WcScanState WcCounts :=
    { initial := {}
      step := fun state input => (wcScanChunk mode state input gnuSpaces, ByteArray.empty)
      finish := fun state => (ByteArray.empty, state.counts) }
  runByteStream file ByteChunkSize.fourMiB transducer

/-- The C locale treats non-ASCII bytes as non-printing; UTF-8 locales decode
complete scalar values before counting characters or measuring line width. -/
inductive WcLocale where
  | c | utf8
  deriving BEq, DecidableEq

private def wcLocale : IO WcLocale := do
  return if (← unicodeLocale) then .utf8 else .c

/-- State sufficient to decode a scalar value across any chunk boundary. -/
structure WcUtf8Decoder where
  remaining : Nat := 0
  value : Nat := 0
  minimum : Nat := 0

private def wcAsciiLimit : Nat := 0x80
private def wcContinuationLimit : Nat := 0xc0

namespace WcUtf8Decoder

-- C0 and C1 would encode overlong sequences. F5 and above exceed U+10FFFF.
private def firstTwoByteLead : Nat := 0xc2
private def firstThreeByteLead : Nat := 0xe0
private def firstFourByteLead : Nat := 0xf0
private def lastFourByteLead : Nat := 0xf4

-- A lead contributes five, four or three payload bits. Each continuation adds six.
private def twoByteLeadModulus : Nat := 32
private def threeByteLeadModulus : Nat := 16
private def fourByteLeadModulus : Nat := 8
private def continuationRadix : Nat := 64

private def minThreeByteScalar : Nat := 0x800
private def minFourByteScalar : Nat := 0x10000
private def firstSurrogate : Nat := 0xd800
private def lastSurrogate : Nat := 0xdfff
private def maxScalar : Nat := 0x10ffff

private def start (byte : UInt8) : WcUtf8Decoder × Option Nat :=
  let b := byte.toNat
  if b < wcAsciiLimit then ({}, some b)
  else if b >= firstTwoByteLead && b < firstThreeByteLead then
    ({ remaining := 1, value := b % twoByteLeadModulus, minimum := wcAsciiLimit }, none)
  else if b >= firstThreeByteLead && b < firstFourByteLead then
    ({ remaining := 2, value := b % threeByteLeadModulus, minimum := minThreeByteScalar }, none)
  else if b >= firstFourByteLead && b <= lastFourByteLead then
    ({ remaining := 3, value := b % fourByteLeadModulus, minimum := minFourByteScalar }, none)
  else ({}, none)

/-- A malformed sequence is discarded; its first non-continuation byte is
processed as the start of the next sequence. -/
private def feed (decoder : WcUtf8Decoder) (byte : UInt8) :
    WcUtf8Decoder × Option Nat :=
  if decoder.remaining == 0 then start byte
  else if byte.toNat < wcAsciiLimit || byte.toNat >= wcContinuationLimit then start byte
  else
    let value := decoder.value * continuationRadix + byte.toNat % continuationRadix
    if decoder.remaining > 1 then
      ({ decoder with remaining := decoder.remaining - 1, value := value }, none)
    else if value >= decoder.minimum && value <= maxScalar &&
        !(value >= firstSurrogate && value <= lastSurrogate) then
      ({}, some value)
    else ({}, none)

end WcUtf8Decoder

private theorem wcUtf8Ascii (byte : UInt8) (h : byte.toNat < 128) :
    (WcUtf8Decoder.start byte).2 = some byte.toNat := by
  simp [WcUtf8Decoder.start, wcAsciiLimit, h]

/-- UTF-8 locale whitespace plus GNU's optional nonbreaking separators. -/
@[inline] private def wcUnicodeSpace (c : Nat) (gnuSpaces : Bool) : Bool :=
  c == wcSpaceByte.toNat || (c >= wcTab.toNat && c <= wcCarriageReturn.toNat) || c == 0x1680 ||
  (c >= 0x2000 && c <= 0x200a && c != 0x2007) ||
  c == 0x2028 || c == 0x2029 || c == 0x205f || c == 0x3000 ||
  (gnuSpaces && (c == wcNoBreakSpace.toNat || c == 0x2007 || c == 0x202f || c == 0x2060))

/-- Classifying a single byte as its own code point agrees with the Unicode
classifier over the entire byte range, including optional GNU nonbreaking space. -/
theorem wcSpace_unicode (byte : UInt8) (gnuSpaces : Bool) :
    wcSpace byte gnuSpaces = wcUnicodeSpace byte.toNat gnuSpaces := by
  have bound := UInt8.toNat_lt byte
  apply Bool.eq_iff_iff.mpr
  simp only [wcSpace, wcUnicodeSpace, wcSpaceByte, wcNoBreakSpace, wcTab, wcCarriageReturn,
    Bool.or_eq_true, Bool.and_eq_true,
    decide_eq_true_eq, beq_iff_eq, bne_iff_ne, ge_iff_le, UInt8.le_iff_toNat_le,
    ← UInt8.toNat_inj, UInt8.toNat_ofNat]
  cases gnuSpaces <;> simp <;> constructor <;> intro h <;> omega

#guard wcSpace 160 true && !wcSpace 160 false
#guard wcUnicodeSpace 0x2007 true && !wcUnicodeSpace 0x2007 false
#guard wcUnicodeSpace 0x2008 false && !wcUnicodeSpace 0x200b true

/-- Terminal cell width for printable Unicode scalar values. -/
private def wcUnicodeWidth (c : Nat) : Nat :=
  if c < wcSpaceByte.toNat || (c >= wcDelete.toNat && c < wcNoBreakSpace.toNat) then 0
  else if c < wcDelete.toNat then 1
  else if wcZeroCellCategory c then 0
  else if c >= 0x1100 && (
      c <= 0x115f || c == 0x2329 || c == 0x232a ||
      (c >= 0x2e80 && c <= 0xa4cf) ||
      (c >= 0xac00 && c <= 0xd7a3) ||
      (c >= 0xf900 && c <= 0xfaff) ||
      (c >= 0xfe10 && c <= 0xfe19) ||
      (c >= 0xfe30 && c <= 0xfe6f) ||
      (c >= 0xff00 && c <= 0xff60) ||
      (c >= 0xffe0 && c <= 0xffe6) ||
      (c >= 0x1f300 && c <= 0x1faff) ||
      (c >= 0x20000 && c <= 0x3fffd)) then 2
  else 1

private theorem wcUnicodeWidth_le_two (c : Nat) : wcUnicodeWidth c ≤ 2 := by
  unfold wcUnicodeWidth
  split
  · omega
  · split
    · omega
    · split
      · omega
      · split <;> omega

#guard wcUnicodeWidth 0x00ad == 0 && wcUnicodeWidth 0x0903 == 1
#guard wcUnicodeWidth 0x3099 == 0 && wcUnicodeWidth 0x309b == 2
#guard wcUnicodeWidth 0xe01ef == 0 && wcUnicodeWidth 0xe01f0 == 1

/-- The text scan keeps only a decoder, counters, and the current line width. -/
structure WcTextState where
  counts : WcCounts := {}
  column : Nat := 0
  inWord : Bool := false
  decoder : WcUtf8Decoder := {}

/-- Word-only UTF-8 scanning avoids character-width work on ASCII inputs. -/
structure WcUnicodeWordState where
  lines : Nat := 0
  words : Nat := 0
  bytes : Nat := 0
  inWord : Bool := false
  decoder : WcUtf8Decoder := {}

def wcUnicodeWordChunk (mode : WcScanMode) (state : WcUnicodeWordState)
    (input : ByteArray) (gnuSpaces : Bool := true) : WcUnicodeWordState := Id.run do
  if input.data.all (fun byte => byte.toNat < wcAsciiLimit) then
    let pendingWord := state.decoder.remaining > 0 && !state.inWord
    let scanned := wcScanChunk mode
      { lines := state.lines, words := state.words + if pendingWord then 1 else 0,
        bytes := state.bytes, inWord := state.inWord || pendingWord } input gnuSpaces
    return { lines := scanned.lines, words := scanned.words, bytes := scanned.bytes,
             inWord := scanned.inWord }
  let mut lines := state.lines
  let mut words := state.words
  let mut inWord := state.inWord
  let mut decoder := state.decoder
  for byte in input do
    if byte.toNat < wcAsciiLimit then
      if decoder.remaining > 0 then
        if !inWord then
          words := words + 1
          inWord := true
        decoder := {}
      if byte == wcLineFeed then lines := lines + 1
      if wcSpace byte gnuSpaces then inWord := false
      else if !inWord then
        words := words + 1
        inWord := true
    else
      if decoder.remaining > 0 && byte.toNat >= wcContinuationLimit && !inWord then
        words := words + 1
        inWord := true
      let (next, scalar) := decoder.feed byte
      decoder := next
      match scalar with
      | some c =>
          if wcUnicodeSpace c gnuSpaces then inWord := false
          else if !inWord then
            words := words + 1
            inWord := true
      | none =>
          if decoder.remaining == 0 && !inWord then
            words := words + 1
            inWord := true
  return { lines := lines, words := words, bytes := state.bytes + input.size,
           inWord := inWord, decoder := decoder }

private def wcUnicodeWordFile (mode : WcScanMode) (file : String)
    (gnuSpaces : Bool) : IO WcCounts := do
  let transducer : ByteStreamTransducer WcUnicodeWordState WcCounts :=
    { initial := {}
      step := fun state input => (wcUnicodeWordChunk mode state input gnuSpaces, ByteArray.empty)
      finish := fun state => (ByteArray.empty,
        { lines := state.lines,
          words := state.words + if state.decoder.remaining > 0 && !state.inWord then 1 else 0,
          bytes := state.bytes }) }
  runByteStream file ByteChunkSize.fourMiB transducer

structure WcUnicodeCharState where
  chars : Nat := 0
  bytes : Nat := 0
  decoder : WcUtf8Decoder := {}

/-- ASCII chunks contribute one character per byte without decoding. -/
def wcUnicodeCharChunk (state : WcUnicodeCharState)
    (input : ByteArray) : WcUnicodeCharState := Id.run do
  if input.data.all (fun byte => byte.toNat < wcAsciiLimit) then
    return { chars := state.chars + input.size, bytes := state.bytes + input.size }
  let mut chars := state.chars
  let mut decoder := state.decoder
  for byte in input do
    if byte.toNat < wcAsciiLimit then
      chars := chars + 1
      decoder := {}
    else
      let (next, scalar) := decoder.feed byte
      decoder := next
      if scalar.isSome then chars := chars + 1
  return { chars := chars, bytes := state.bytes + input.size, decoder := decoder }

private def wcUnicodeCharFile (file : String) : IO WcCounts := do
  let transducer : ByteStreamTransducer WcUnicodeCharState WcCounts :=
    { initial := {}
      step := fun state input => (wcUnicodeCharChunk state input, ByteArray.empty)
      finish := fun state => (ByteArray.empty,
        { chars := state.chars, bytes := state.bytes }) }
  runByteStream file ByteChunkSize.fourMiB transducer

structure WcWidthState where
  column : Nat := 0
  maximum : Nat := 0
  decoder : WcUtf8Decoder := {}

@[inline] private def wcResetsColumn (byte : UInt8) : Bool :=
  byte == wcLineFeed || byte == wcCarriageReturn || byte == wcFormFeed

@[inline] private def wcAdvanceColumn (column : Nat) (byte : UInt8) : Nat :=
  if byte == wcTab then TabWidth.eight.next column
  else if byte >= wcSpaceByte && byte < wcDelete then column + 1
  else column

/-- Only the current terminal column and maximum are needed for `-L`. -/
def wcWidthChunk (locale : WcLocale) (state : WcWidthState)
    (input : ByteArray) : WcWidthState := Id.run do
  let mut column := state.column
  let mut maximum := state.maximum
  let mut decoder := state.decoder
  for byte in input do
    if byte.toNat < wcAsciiLimit then
      if decoder.remaining > 0 then decoder := {}
      if wcResetsColumn byte then
        maximum := max maximum column
        column := 0
      else column := wcAdvanceColumn column byte
    else if locale == .utf8 then
      let (next, scalar) := decoder.feed byte
      decoder := next
      if let some c := scalar then column := column + wcUnicodeWidth c
  return { column := column, maximum := max maximum column, decoder := decoder }

#guard (wcWidthChunk .utf8 {} "e\u0301\u20dd\u200d界".toUTF8).maximum == 3

private def wcWidthFile (locale : WcLocale) (file : String) : IO WcCounts := do
  let transducer : ByteStreamTransducer WcWidthState WcCounts :=
    { initial := {}
      step := fun state input => (wcWidthChunk locale state input, ByteArray.empty)
      finish := fun state => (ByteArray.empty, { maxLine := state.maximum }) }
  runByteStream file ByteChunkSize.fourMiB transducer

/-- A pure, bounded-memory Unicode scan; UTF-8 sequences may cross chunks. -/
def wcTextChunk (locale : WcLocale) (state : WcTextState)
    (input : ByteArray) (gnuSpaces : Bool := true) : WcTextState := Id.run do
  let mut lines := state.counts.lines
  let mut words := state.counts.words
  let mut chars := state.counts.chars
  let mut maxLine := state.counts.maxLine
  let mut column := state.column
  let mut inWord := state.inWord
  let mut decoder := state.decoder
  for byte in input do
    let b := byte.toNat
    if b < wcAsciiLimit then
      if locale == .utf8 && decoder.remaining > 0 then
        if !inWord then
          words := words + 1
          inWord := true
        decoder := {}
      if byte == wcLineFeed then
        lines := lines + 1
      chars := chars + 1
      if wcSpace byte gnuSpaces then inWord := false
      else if !inWord then
        words := words + 1
        inWord := true
      if wcResetsColumn byte then column := 0
      else column := wcAdvanceColumn column byte
      maxLine := max maxLine column
    else if locale == .c then
      if wcSpace byte gnuSpaces then inWord := false
      else if !inWord then
        words := words + 1
        inWord := true
    else
      if decoder.remaining > 0 && b >= wcContinuationLimit && !inWord then
        words := words + 1
        inWord := true
      let (next, scalar) := decoder.feed byte
      decoder := next
      match scalar with
      | some c =>
          chars := chars + 1
          if wcUnicodeSpace c gnuSpaces then inWord := false
          else if !inWord then
            words := words + 1
            inWord := true
          column := column + wcUnicodeWidth c
          maxLine := max maxLine column
      | none =>
          if decoder.remaining == 0 && !inWord then
            words := words + 1
            inWord := true
  return { counts := { lines := lines, words := words,
                       chars := if locale == .c then state.counts.bytes + input.size else chars,
                       bytes := state.counts.bytes + input.size, maxLine := maxLine }
           column := column, inWord := inWord, decoder := decoder }

private def wcTextFile (locale : WcLocale) (file : String) (gnuSpaces : Bool) : IO WcCounts := do
  let transducer : ByteStreamTransducer WcTextState WcCounts :=
    { initial := {}
      step := fun state input => (wcTextChunk locale state input gnuSpaces, ByteArray.empty)
      finish := fun state => (ByteArray.empty,
        { state.counts with
          words := state.counts.words +
            if locale == .utf8 && state.decoder.remaining > 0 && !state.inWord then 1 else 0 }) }
  runByteStream file ByteChunkSize.fourMiB transducer

private inductive WcTotalMode where
  | automatic | always | onlyTotal | never
  deriving BEq

private def wcTotalModes : List (String × WcTotalMode) :=
  [("auto", .automatic), ("always", .always), ("only", .onlyTotal), ("never", .never)]

private def wcNonRegularMinWidth : Nat := 7

/-- GNU aligns rows using the combined size of regular inputs, even when
the byte count or the total row is hidden. Pipes need at least seven places. -/
private def wcNumberWidth (files : List (Except String String)) (columns : List WcColumn)
    (mode : WcTotalMode) : IO Nat := do
  if mode == .onlyTotal || (files.length == 1 && columns.length == 1) then return 1
  let mut minimum := 1
  let mut bytes := 0
  for entry in files do
    let .ok file := entry | continue
    let path : System.FilePath := if file == "-" then "/dev/stdin" else file
    -- Report missing operands once, when reading them.
    let .ok md ← path.metadata.toBaseIO | continue
    if md.type == .file then bytes := bytes + md.byteSize.toNat
    else minimum := wcNonRegularMinWidth
  return max minimum (toString bytes).length

private inductive WcSource where
  | operands (files : List String)
  | fileList (path : String)
  deriving BEq

private inductive WcRequest where
  | help
  | version
  | count (columns : List WcColumn) (mode : WcTotalMode) (source : WcSource)
  deriving BEq

private def wcParse (prog : String) (unicode : Bool) (args : List String) :
    Except String WcRequest := do
  let hint := s!"Try '{prog} --help' for more information."
  let mut rest := args
  let mut selected : List WcColumn := []
  let mut filesRev : List String := []
  let mut filesFrom : Option String := none
  let mut mode := WcTotalMode.automatic
  while !rest.isEmpty do
    let a :: more := rest | break
    rest := more
    if a == "--" then break
    if a == "-" then
      filesRev := a :: filesRev
    else if a.startsWith "--" then
      if a == "--help" then return .help
      if a == "--version" then return .version
      let name := (a.splitOn "=").headD a
      let option := ["--total", "--files0-from"].find? (fun opt =>
        name.length > "--".length && opt.startsWith name)
      if let some opt := option then
        let mut value := (a.drop (name.length + 1)).copy
        if name == a then
          let arg :: tail := rest | throw s!"option '{opt}' requires an argument\n{hint}"
          value := arg
          rest := tail
        if opt == "--files0-from" then
          filesFrom := some value
          continue
        let choices := wcTotalModes.filter (fun (key, _) => key.startsWith value)
        let [(_, chosen)] := choices | do
          let reason := if choices.isEmpty then "invalid" else "ambiguous"
          let valid := "\n".intercalate (wcTotalModes.map fun (key, _) => s!"  - '{key}'")
          throw s!"{reason} argument '{value}' for '--total'\nValid arguments are:\n{valid}\n{hint}"
        mode := chosen
        continue
      match wcLongColumn? a with
      | some column => selected := column :: selected
      | none => throw s!"invalid option -- '{a}'"
    else if a.startsWith "-" && a.length > 1 then
      for c in a.toList.drop 1 do
        match wcShortColumn? c with
        | some column => selected := column :: selected
        | none => throw s!"invalid option -- '{c}'"
    else
      filesRev := a :: filesRev
  let files := filesRev.reverse ++ rest
  let columns : List WcColumn :=
    if selected.isEmpty then [.lines, .words, .bytes]
    else ([.lines, .words, .chars, .bytes, .maxLine] : List WcColumn).filter selected.contains
  let some path := filesFrom | return .count columns mode (.operands files)
  if let extra :: _ := files then
    throw s!"extra operand {shellQuotePath extra unicode}\nfile operands cannot be combined with --files0-from\n{hint}"
  return .count columns mode (.fileList path)

#guard (wcParse "wc" false ["--files0-from=first", "-cl", "--files0-from", "-", "--total=only"]).toOption ==
  some (.count [.lines, .bytes] .onlyTotal (.fileList "-"))
#guard (wcParse "wc" false ["--", "--files0-from=x"]).toOption ==
  some (.count [.lines, .words, .bytes] .automatic (.operands ["--files0-from=x"]))
#guard (wcParse "wc" false ["--files0-from=-", "--", "-"]).toOption.isNone

private def wcDiagnosticPath (path : String) (unicode : Bool) : String :=
  if path.isEmpty || path.startsWith "#" || path.startsWith "~" ||
      path.toList.any (fun c => c.toNat ≤ wcSpaceByte.toNat ||
        (c.toNat ≥ wcDelete.toNat && (!unicode || c.toNat < wcNoBreakSpace.toNat)) ||
        ":'\"\\$;&|<>*?[](){}!`".contains c) then shellQuotePath path unicode
  else path

-- Validate each record independently. A bad name still occupies its position
-- in diagnostics and in the decision to print an automatic total.
private def wcListedFile (label : String) (index : Nat) (record : DelimitedRecord) :
    Except String String := do
  let some name := String.fromUTF8? record.bytes
    | throw s!"{label}:{index}: invalid UTF-8 file name"
  if name.isEmpty then throw s!"{label}:{index}: invalid zero-length file name"
  if label == "-" && name == "-" then
    throw "when reading file names from standard input, no file name of '-' allowed"
  return name

#guard (wcListedFile "names" 2 ⟨"-".toUTF8⟩).toOption == some "-"
#guard (wcListedFile "-" 2 ⟨"-".toUTF8⟩).toOption.isNone
#guard (wcListedFile "-" 2 ⟨"a\nb".toUTF8⟩).toOption == some "a\nb"

private inductive WcInputs where
  | known (files : List (Except String String))
  | stream (label : String) (reader : DelimitedReader)

private def wcFileListPreloadLimit : UInt64 := 10 * 1024 * 1024
private def wcFileListTerminator : UInt8 := 0

/-- As in GNU wc, pre-read regular lists up to 10 MiB for column alignment.
For pipes and larger lists, count each file immediately with unpadded columns. -/
private def wcInputs (source : WcSource) (unicode : Bool) : IO WcInputs := do
  match source with
  | .operands files => return .known ((operandsOrStdin files).map Except.ok)
  | .fileList path =>
    let label := wcDiagnosticPath path unicode
    let file : System.FilePath := if path == "-" then "/dev/stdin" else path
    let info ← file.metadata.toBaseIO
    let regular := info.toOption.filter (·.type == .file)
    let handle ← try
      if path == "-" then IO.getStdin else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk file .read
    catch e =>
      throw (IO.userError s!"cannot open {shellQuotePath path unicode} for reading: {describeError e}")
    -- A buffered read on a FIFO can block while the producer waits for output.
    let mut reader : DelimitedReader :=
      { handle, terminator := wcFileListTerminator,
        chunkSize := if regular.isSome then ByteChunkSize.sixtyFourKiB.value else 1 }
    let some md := regular | return .stream label reader
    if md.byteSize > wcFileListPreloadLimit then return .stream label reader
    let mut names : Array (Except String String) := #[]
    repeat
      let .ok (next, record) ← reader.next.toBaseIO
        | throw (IO.userError s!"cannot read file names from {shellQuotePath path unicode}")
      let some record := record | break
      names := names.push (wcListedFile label (names.size + 1) record)
      reader := next
    return .known names.toList

private def WcInputs.next (input : WcInputs) (index : Nat) :
    IO (Option (Except String String × WcInputs)) := do
  match input with
  | .known [] => return none
  | .known (name :: rest) => return some (name, .known rest)
  | .stream label reader =>
    let (next, some record) ← reader.next | return none
    return some (wcListedFile label index record, .stream label next)

def WcCounts.accumulate (a b : WcCounts) : WcCounts :=
  { lines := a.lines + b.lines, words := a.words + b.words, chars := a.chars + b.chars,
    bytes := a.bytes + b.bytes, maxLine := max a.maxLine b.maxLine }

/-- Totals sum every column except the maximum line width, which takes the maximum. -/
theorem WcCounts.total_column (rows : List WcCounts) (start : WcCounts) (c : WcColumn) :
    c.value (rows.foldl WcCounts.accumulate start) =
      (rows.map c.value).foldl (if c == .maxLine then max else Nat.add) (c.value start) := by
  induction rows generalizing start with
  | nil => rfl
  | cons row rows ih =>
    rw [List.foldl_cons, ih, List.map_cons, List.foldl_cons]
    cases c <;> rfl

/-- `wc [-clmwL] [--total=WHEN] [FILE]...` or `wc [OPTION]... --files0-from=F`. -/
def runWc : Applet := fun prog args => do
  let locale ← wcLocale
  let (columns, mode, source) ← match wcParse prog (locale == .utf8) args with
    | .ok .help => return ← helpAndExit prog "wc [OPTION]... [FILE]...\n  or:  wc [OPTION]... --files0-from=F"
    | .ok .version => return ← versionAndExit prog
    | .ok (.count cols mode source) => pure (cols, mode, source)
    | .error msg =>
      reportError prog msg
      return exitFail
  let gnuSpaces := (← IO.getEnv "POSIXLY_CORRECT").isNone
  let needsComplex := columns.contains .maxLine ||
    (locale == .utf8 && (columns.contains .chars || columns.contains .words))
  let needsLines := columns.contains .lines
  let needsWords := columns.contains .words
  let scanMode := match needsLines, needsWords with
    | true, true => WcScanMode.linesAndWords
    | true, false => .lines
    | false, true => .words
    | false, false => .bytes
  let mut inputs ← try wcInputs source (locale == .utf8) catch e =>
    reportError prog (describeError e)
    return exitFail
  let width ← match inputs with
    | .known files => wcNumberWidth files columns mode
    | .stream .. => pure 1
  let printCounts (counts : WcCounts) (name : Option String) : IO Unit := do
    let cells := columns.map fun column => padLeft width ' ' (toString (column.value counts))
    let suffix := match name with
      | some label => " " ++ (if label.contains '\n' then shellQuotePath label (locale == .utf8) else label)
      | none => ""
    IO.println (" ".intercalate cells ++ suffix)
  let mut total : WcCounts := {}
  let mut status := exitOk
  let mut visited := 0
  repeat
    let result ← try inputs.next (visited + 1) catch e =>
      if let .stream label _ := inputs then
        let reason := match e with
          | .inappropriateType .. => "Is a directory"
          | _ => describeError e
        reportError prog s!"{label}: read error: {reason}"
      status := exitFail
      break
    let some (entry, rest) := result | break
    inputs := rest
    visited := visited + 1
    let file ← match entry with
      | .ok file => pure file
      | .error msg =>
        reportError prog msg
        status := exitFail
        continue
    try
      let counts ←
        if columns == [.maxLine] then wcWidthFile locale file
        else if locale == .utf8 && columns == [.chars] then wcUnicodeCharFile file
        else if locale == .utf8 && needsWords && !columns.contains .chars &&
            !columns.contains .maxLine then wcUnicodeWordFile scanMode file gnuSpaces
        else if needsComplex then wcTextFile locale file gnuSpaces
        else wcScanFile scanMode file gnuSpaces
      let counts := if locale == .c && columns.contains .chars then
        { counts with chars := counts.bytes }
        else counts
      total := total.accumulate counts
      if mode != .onlyTotal then
        printCounts counts (if source == .operands [] then none else some file)
        if let .stream .. := inputs then (← IO.getStdout).flush
    catch e =>
      reportFileError prog (wcDiagnosticPath file (locale == .utf8)) e
      status := exitFail
  if mode == .onlyTotal then
    printCounts total none
  else if mode == .always || (mode == .automatic && visited > 1) then
    printCounts total (some "total")
  return status

/-- Standalone entry point for `wc`. -/
abbrev WcApplet := AppletTag "wc" runWc

end Lutils
