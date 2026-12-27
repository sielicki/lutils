-- SPDX-License-Identifier: Apache-2.0
/- Streaming, byte-preserving line selection. -/
import Lutils.Shared.DelimitedReader
import Lutils.Shared.Path
import Lutils.Grep.Perl
import Lutils.Grep.Regex

namespace Lutils

/-- A search pattern is independent of the storage used for input records. -/
structure GrepPattern where
  bytes : ByteArray
  compiled : Option GrepRegex := none

inductive GrepSyntax where
  | basic | extended | fixed | perl
  deriving BEq

structure GrepOptions where
  mode : GrepSyntax := .basic
  program : Option GrepPerl.Program := none
  patterns : List GrepPattern := []
  patternFiles : List String := []
  ignoreCase : Bool := false
  invert : Bool := false
  lineNumber : Bool := false
  byteOffset : Bool := false
  count : Bool := false
  filesWithMatches : Bool := false
  filesWithoutMatch : Bool := false
  quiet : Bool := false
  noMessages : Bool := false
  showFilename : Option Bool := none
  wholeLine : Bool := false
  wholeWord : Bool := false
  onlyMatching : Bool := false
  zeroTerminated : Bool := false
  nullNames : Bool := false
  recurse : Bool := false
  followLinks : Bool := false
  fileRules : List (Bool × GrepRegex) := []
  excludeDirs : List GrepRegex := []
  maxCount : Option Nat := none
  operands : List String := []

/-- ASCII case folding is byte preserving outside the ASCII alphabet. -/
def grepFold (ignoreCase : Bool) (byte : UInt8) : UInt8 :=
  if ignoreCase && 65 ≤ byte.toNat && byte.toNat ≤ 90 then byte + 32 else byte

theorem grepFold_identity (byte : UInt8) : grepFold false byte = byte := by
  simp [grepFold]

def grepFoldBytes (ignoreCase : Bool) (bytes : ByteArray) : ByteArray :=
  ByteArray.mk (bytes.data.map (grepFold ignoreCase))

/-- Match a fixed pattern at a known byte position. -/
def grepAt (pattern line : ByteArray) (offset : Nat) (ignoreCase : Bool) : Bool := Id.run do
  if hfit : offset + pattern.size ≤ line.size then
    for h : i in [:pattern.size] do
      have hi : i < pattern.size := h.2.1
      let a := pattern[i]'hi
      let b := line[offset + i]'(by omega)
      if grepFold ignoreCase a != grepFold ignoreCase b then return false
    return true
  else return false

theorem grepAt_too_long (pattern line : ByteArray) (offset : Nat)
    (ignoreCase : Bool) (h : line.size < offset + pattern.size) :
    grepAt pattern line offset ignoreCase = false := by
  simp [grepAt, Nat.not_le.mpr h]

/-- ASCII word bytes for `-w` boundaries. -/
def grepWordByte (byte : UInt8) : Bool :=
  (65 ≤ byte.toNat && byte.toNat ≤ 90) ||
  (97 ≤ byte.toNat && byte.toNat ≤ 122) ||
  (48 ≤ byte.toNat && byte.toNat ≤ 57) || byte == 95

def grepBoundary (line : ByteArray) (start length : Nat) : Bool :=
  let left := if hstart : start = 0 then true
    else if hsize : start ≤ line.size then
      !grepWordByte (line[start - 1]'(by omega))
    else true
  let right := if hend : start + length < line.size then
      !grepWordByte (line[start + length]'hend)
    else true
  left && right

/-- Pure fixed-string search. It returns the first eligible match position. -/
def grepFindFixed (pattern line : ByteArray) (ignoreCase wholeLine wholeWord : Bool) :
    Option Nat := Id.run do
  if wholeLine then
    if pattern.size == line.size && grepAt pattern line 0 ignoreCase then return some 0
    return none
  if hfit : pattern.size ≤ line.size then
    if hpat : 0 < pattern.size then
      let first := grepFold ignoreCase (pattern[0]'hpat)
      let limit := line.size - pattern.size + 1
      for h : offset in [:limit] do
        have hcurrent : offset < limit := h.2.1
        have hline : offset < line.size := by dsimp [limit] at hcurrent; omega
        if grepFold ignoreCase (line[offset]'hline) == first &&
            grepAt pattern line offset ignoreCase &&
            (!wholeWord || grepBoundary line offset pattern.size) then
          return some offset
    else
      for offset in [:line.size + 1] do
        if grepAt pattern line offset ignoreCase &&
            (!wholeWord || grepBoundary line offset 0) then
          return some offset
  else return none
  return none

theorem grepFindFixed_wholeLine_length (pattern line : ByteArray) (ignoreCase word : Bool)
    (h : pattern.size ≠ line.size) :
    grepFindFixed pattern line ignoreCase true word = none := by
  simp [grepFindFixed, h]

def GrepOptions.matches (opts : GrepOptions) (line : ByteArray) : Bool :=
  opts.patterns.any fun pattern =>
    if opts.mode == .fixed then
      (grepFindFixed pattern.bytes line opts.ignoreCase opts.wholeLine opts.wholeWord).isSome
    else
      match pattern.compiled with
      | none => false
      | some regex =>
          let input := grepFoldBytes opts.ignoreCase line
          let regex := if opts.wholeLine then
            { regex with startAnchor := true, endAnchor := true } else regex
          if opts.wholeWord then
            regex.matchesBounds input fun start stop => grepBoundary input start (stop - start)
          else regex.matches input

/-- Inversion changes selection, not the underlying match result. -/
def GrepOptions.selects (opts : GrepOptions) (line : ByteArray) : Bool :=
  opts.matches line != opts.invert

/-- The next nonempty match for `-o`; output offsets refer to the original line. -/
def GrepOptions.firstPositive (opts : GrepOptions) (line : ByteArray)
    (fromOffset : Nat) : Option (Nat × Nat) := Id.run do
  let mut best : Option (Nat × Nat) := none
  for pattern in opts.patterns do
    let candidate := if opts.mode == .fixed then Id.run do
      let mut found := none
      for start in [fromOffset:line.size + 1] do
        if pattern.bytes.size > 0 && grepAt pattern.bytes line start opts.ignoreCase &&
            (!opts.wholeLine || (start == 0 && pattern.bytes.size == line.size)) &&
            (!opts.wholeWord || grepBoundary line start pattern.bytes.size) then
          found := some (start, start + pattern.bytes.size)
          break
      return found
    else match pattern.compiled with
      | none => none
      | some regex =>
          let regex := if opts.wholeLine then
            { regex with startAnchor := true, endAnchor := true } else regex
          regex.findPositive (grepFoldBytes opts.ignoreCase line) fromOffset
    if let some (start, stop) := candidate then
      if !opts.wholeWord || grepBoundary line start (stop - start) then
        match best with
        | none => best := some (start, stop)
        | some (oldStart, oldStop) =>
          if start < oldStart || (start == oldStart && stop > oldStop) then
            best := some (start, stop)
  return best

theorem GrepOptions.selects_inverted (opts : GrepOptions) (line : ByteArray) :
    ({ opts with invert := !opts.invert }).selects line = !opts.selects line := by
  cases opts <;> simp [GrepOptions.selects, GrepOptions.matches]

/-- A Perl match may exhaust its budget. Propagate that error even under `-v`. -/
def GrepOptions.selectRecord (opts : GrepOptions) (line : ByteArray) : Except String Bool :=
  match opts.program with
  | none => .ok (opts.selects line)
  | some program => do
    let hit ← GrepPerl.search program line 0 false opts.wholeLine opts.wholeWord
    return hit.isSome != opts.invert

theorem GrepOptions.selectRecord_inverted (opts : GrepOptions) (line : ByteArray) :
    ({ opts with invert := !opts.invert }).selectRecord line =
      (!·) <$> opts.selectRecord line := by
  cases hp : opts.program with
  | none =>
    simp only [GrepOptions.selectRecord, hp]
    exact congrArg Except.ok (opts.selects_inverted line)
  | some program =>
    simp only [GrepOptions.selectRecord, hp]
    cases GrepPerl.search program line 0 false opts.wholeLine opts.wholeWord with
    | error => rfl
    | ok hit => cases hit <;> cases opts.invert <;> rfl

private def addGlob (opts : GrepOptions) (arg value : String) : GrepOptions :=
  let glob := grepCompileGlob value
  if arg == "--exclude-dir" then { opts with excludeDirs := glob :: opts.excludeDirs }
  else { opts with fileRules := (arg == "--include", glob) :: opts.fileRules }

private inductive GrepShort where
  | done (opts : GrepOptions)
  | needsValue (flag : Char) (setValue : String → Except String GrepOptions)

/-- Only the outer parser consumes argv. A short-option group recurses on its
own remaining characters and may request one more argument from its caller. -/
def grepParse (args : List String) : Except String GrepOptions :=
  go {} args
where
  go (opts : GrepOptions) : List String → Except String GrepOptions
    | [] => .ok opts
    | arg :: rest =>
      if arg == "--" then .ok { opts with operands := opts.operands ++ rest }
      else if arg == "-" || !arg.startsWith "-" then
        go { opts with operands := opts.operands ++ [arg] } rest
      else if arg == "--fixed-strings" then go { opts with mode := .fixed } rest
      else if arg == "--basic-regexp" then go { opts with mode := .basic } rest
      else if arg == "--perl-regexp" then go { opts with mode := .perl } rest
      else if arg == "--extended-regexp" then go { opts with mode := .extended } rest
      else if arg == "--ignore-case" then go { opts with ignoreCase := true } rest
      else if arg == "--invert-match" then go { opts with invert := true } rest
      else if arg == "--line-number" then go { opts with lineNumber := true } rest
      else if arg == "--byte-offset" then go { opts with byteOffset := true } rest
      else if arg == "--count" then go { opts with count := true } rest
      else if arg == "--files-with-matches" then go { opts with filesWithMatches := true } rest
      else if arg == "--files-without-match" then go { opts with filesWithoutMatch := true } rest
      else if arg == "--quiet" || arg == "--silent" then go { opts with quiet := true } rest
      else if arg == "--no-messages" then go { opts with noMessages := true } rest
      else if arg == "--with-filename" then go { opts with showFilename := some true } rest
      else if arg == "--no-filename" then go { opts with showFilename := some false } rest
      else if arg == "--line-regexp" then go { opts with wholeLine := true } rest
      else if arg == "--word-regexp" then go { opts with wholeWord := true } rest
      else if arg == "--only-matching" then go { opts with onlyMatching := true } rest
      else if arg == "--null-data" then go { opts with zeroTerminated := true } rest
      else if arg == "--null" then go { opts with nullNames := true } rest
      else if arg == "--recursive" then go { opts with recurse := true, followLinks := false } rest
      else if arg == "--dereference-recursive" then
        go { opts with recurse := true, followLinks := true } rest
      else if ["--include", "--exclude", "--exclude-dir"].contains arg then
        match rest with
        | [] => .error s!"option '{arg}' requires an argument"
        | value :: tail => go (addGlob opts arg value) tail
      else if arg.startsWith "--include=" || arg.startsWith "--exclude=" ||
              arg.startsWith "--exclude-dir=" then
        let flag := (arg.takeWhile (· != '=')).copy
        go (addGlob opts flag (arg.drop (flag.length + 1)).copy) rest
      else if arg == "--regexp" then
        match rest with
        | [] => .error "option '--regexp' requires an argument"
        | value :: tail => go { opts with patterns := opts.patterns ++ [{ bytes := value.toUTF8 }] } tail
      else if arg.startsWith "--regexp=" then
        go { opts with patterns := opts.patterns ++ [{ bytes := (arg.drop 9).toString.toUTF8 }] } rest
      else if arg == "--file" then
        match rest with
        | [] => .error "option '--file' requires an argument"
        | value :: tail => go { opts with patternFiles := opts.patternFiles ++ [value] } tail
      else if arg.startsWith "--file=" then
        go { opts with patternFiles := opts.patternFiles ++ [(arg.drop 7).toString] } rest
      else if arg == "--max-count" then
        match rest with
        | [] => .error "option '--max-count' requires an argument"
        | value :: tail =>
          match value.toNat? with
          | some n => go { opts with maxCount := some n } tail
          | none => .error s!"invalid max count '{value}'"
      else if arg.startsWith "--max-count=" then
        let value := (arg.drop 12).toString
        match value.toNat? with
        | some n => go { opts with maxCount := some n } rest
        | none => .error s!"invalid max count '{value}'"
      else if arg.startsWith "--" then .error s!"unrecognized option '{arg}'"
      else do
        match ← applyShort opts (arg.drop 1).toString.toList with
        | .done updated => go updated rest
        | .needsValue flag setValue =>
          let value :: tail := rest | throw s!"option requires an argument -- '{flag}'"
          go (← setValue value) tail
  applyShort (opts : GrepOptions) : List Char → Except String GrepShort
    | [] => .ok (.done opts)
    | c :: chars =>
      let next : Option GrepOptions := match c with
        | 'F' => some { opts with mode := .fixed }
        | 'G' => some { opts with mode := .basic }
        | 'P' => some { opts with mode := .perl }
        | 'E' => some { opts with mode := .extended }
        | 'i' => some { opts with ignoreCase := true }
        | 'v' => some { opts with invert := true }
        | 'n' => some { opts with lineNumber := true }
        | 'b' => some { opts with byteOffset := true }
        | 'c' => some { opts with count := true }
        | 'l' => some { opts with filesWithMatches := true }
        | 'L' => some { opts with filesWithoutMatch := true }
        | 'q' => some { opts with quiet := true }
        | 's' => some { opts with noMessages := true }
        | 'H' => some { opts with showFilename := some true }
        | 'h' => some { opts with showFilename := some false }
        | 'x' => some { opts with wholeLine := true }
        | 'w' => some { opts with wholeWord := true }
        | 'o' => some { opts with onlyMatching := true }
        | 'z' => some { opts with zeroTerminated := true }
        | 'Z' => some { opts with nullNames := true }
        | 'r' => some { opts with recurse := true, followLinks := false }
        | 'R' => some { opts with recurse := true, followLinks := true }
        | _ => none
      if let some updated := next then applyShort updated chars
      else if c == 'e' || c == 'f' || c == 'm' then
        let setValue (value : String) : Except String GrepOptions :=
          if c == 'e' then .ok { opts with patterns := opts.patterns ++ [{ bytes := value.toUTF8 }] }
          else if c == 'f' then .ok { opts with patternFiles := opts.patternFiles ++ [value] }
          else match value.toNat? with
            | some n => .ok { opts with maxCount := some n }
            | none => .error s!"invalid max count '{value}'"
        if chars.isEmpty then .ok (.needsValue c setValue)
        else GrepShort.done <$> setValue (String.ofList chars)
      else .error s!"invalid option -- '{c}'"

/-- A separator preserves all flags and appends its suffix literally, in order. -/
theorem grepParse_separator (opts : GrepOptions) (args : List String) :
    grepParse.go opts ("--" :: args) = .ok { opts with operands := opts.operands ++ args } := rfl

#guard match grepParse ["-inm2", "-e", "--", "-fpat", "old", "--", "-v", "--", "tail"] with
  | .ok o => o.ignoreCase && o.lineNumber && o.maxCount == some 2 &&
      o.patterns.map (·.bytes) == ["--".toUTF8] && o.patternFiles == ["pat"] &&
      o.operands == ["old", "-v", "--", "tail"]
  | _ => false
#guard match grepParse ["-im", "3", "-eone", "file"] with
  | .ok o => o.maxCount == some 3 && o.patterns.map (·.bytes) == ["one".toUTF8] &&
      o.operands == ["file"]
  | _ => false
#guard match grepParse ["-if"] with
  | .error msg => msg == "option requires an argument -- 'f'"
  | _ => false

private def grepSplitPatterns (data : ByteArray) : List GrepPattern :=
  if data.isEmpty then [] else Id.run do
    let parts := data.toList.splitOn 10
    let parts := if data[data.size - 1]! == 10 then parts.dropLast else parts
    return parts.map fun bytes => { bytes := ByteArray.mk bytes.toArray : GrepPattern }

/-- Split ERE alternatives outside bracket expressions and escapes. -/
private def grepAlternatives (extended : Bool) (pattern : ByteArray) : List ByteArray :=
  (go [] [] false false pattern.toList).reverse
where
  go (current : List UInt8) (branches : List ByteArray) (inClass escaped : Bool) :
      List UInt8 → List ByteArray
    | [] => ByteArray.mk current.reverse.toArray :: branches
    | 92 :: 124 :: rest =>
      if !extended && !inClass && !escaped then
        go [] (ByteArray.mk current.reverse.toArray :: branches) false false rest
      else go (92 :: current) branches inClass (!escaped) (124 :: rest)
    | byte :: rest =>
      if escaped then go (byte :: current) branches inClass false rest
      else if byte == 92 then go (byte :: current) branches inClass true rest
      else if byte == 91 then go (byte :: current) branches true false rest
      else if byte == 93 then go (byte :: current) branches false false rest
      else if byte == 124 && extended && !inClass then
        go [] (ByteArray.mk current.reverse.toArray :: branches) false false rest
      else go (byte :: current) branches inClass false rest

private def grepOpen (path : String) (terminator : UInt8) : IO DelimitedReader := do
  let handle ← if path == "-" then IO.getStdin
    else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk path .read
  return { handle := handle, terminator := terminator }

private def grepLabel (path : String) : String :=
  if path == "-" then "(standard input)" else path

private def grepPrefix (opts : GrepOptions) (path : String) (showName : Bool)
    (lineNumber byteOffset : Nat) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  if showName then out := (out.fastAppend path.toUTF8).push (if opts.nullNames then 0 else 58)
  if opts.lineNumber then out := (out.fastAppend (toString lineNumber).toUTF8).push 58
  if opts.byteOffset then out := (out.fastAppend (toString byteOffset).toUTF8).push 58
  return out

/-- Find a nonempty literal within one byte-buffer segment. The first-byte
guard avoids entering the full matcher at positions that cannot match. -/
private def grepFindInSegment (pattern chunk : ByteArray) (start stop : Nat) : Bool := Id.run do
  if hpat : 0 < pattern.size then
    if hstart : start ≤ stop then
      if hstop : stop ≤ chunk.size then
        if hlength : pattern.size ≤ stop - start then
          let first := pattern[0]'hpat
          let limit := stop - pattern.size + 1
          for h : offset in [start:limit] do
            have hoffset : offset < limit := h.2.1
            have hbyte : offset < chunk.size := by dsimp [limit] at hoffset; omega
            if chunk[offset]'hbyte == first && grepAt pattern chunk offset false then
              return true
  return false

/-- Only an unfinished record crosses chunk boundaries. Complete unmatched
records in a chunk are never copied into separate byte arrays. -/
structure GrepLiteralScan where
  pending : ByteArray := ByteArray.empty
  found : Bool := false

def GrepLiteralScan.feed (state : GrepLiteralScan) (pattern chunk : ByteArray)
    (terminator : UInt8) : GrepLiteralScan × ByteArray := Id.run do
  let mut pending := state.pending
  let mut found := state.found
  let mut output := ByteArray.empty
  let mut start := 0
  for h : i in [:chunk.size] do
    if chunk[i] == terminator then
      if pending.isEmpty then
        if grepFindInSegment pattern chunk start i then
          output := (output.fastAppend (chunk.extract start i)).push terminator
          found := true
      else
        let record := pending.fastAppend (chunk.extract start i)
        if (grepFindFixed pattern record false false false).isSome then
          output := (output.fastAppend record).push terminator
          found := true
      pending := ByteArray.empty
      start := i + 1
  if start < chunk.size then
    let fragment := chunk.extract start chunk.size
    pending := if pending.isEmpty then fragment else pending.fastAppend fragment
  return ({ pending := pending, found := found }, output)

/-- An empty read leaves the scan state and its output unchanged. -/
theorem GrepLiteralScan.feed_empty (state : GrepLiteralScan) (pattern : ByteArray)
    (terminator : UInt8) :
    state.feed pattern ByteArray.empty terminator = (state, ByteArray.empty) := by
  cases state
  simp [GrepLiteralScan.feed]

def GrepLiteralScan.finish (state : GrepLiteralScan) (pattern : ByteArray)
    (terminator : UInt8) : Bool × ByteArray :=
  if state.pending.isEmpty then (state.found, ByteArray.empty)
  else if (grepFindFixed pattern state.pending false false false).isSome then
    (true, state.pending.push terminator)
  else (state.found, ByteArray.empty)

/-- Single-pattern literal search retains bounded memory even for long lines. -/
private def grepProcessLiteral (path : String) (pattern : ByteArray)
    (terminator : UInt8) : IO Bool := do
  let readChunk ← operandChunkReader path ByteChunkSize.fourMiB
  let output ← IO.getStdout
  let mut state : GrepLiteralScan := {}
  repeat
    let chunk ← readChunk
    if chunk.isEmpty then break
    let (next, bytes) := state.feed pattern chunk terminator
    state := next
    if !bytes.isEmpty then output.write bytes
  let (found, finalBytes) := state.finish pattern terminator
  if !finalBytes.isEmpty then output.write finalBytes
  output.flush
  return found

/-- The fast chunk path applies only when line output needs no extra metadata. -/
private def grepCanScanLiteral (opts : GrepOptions) (showName : Bool) : Bool :=
  opts.mode == .fixed && !opts.ignoreCase && !opts.invert && !showName &&
  !opts.lineNumber && !opts.byteOffset && !opts.count && !opts.filesWithMatches &&
  !opts.filesWithoutMatch && !opts.quiet && !opts.wholeLine && !opts.wholeWord &&
  !opts.onlyMatching && opts.maxCount.isNone

/-- Append a whole record or its nonempty matches. Prefix offsets are relative
to the record, and extracted bytes retain their original case. -/
private def GrepOptions.appendSelected (opts : GrepOptions) (buffer line : ByteArray)
    (terminator : UInt8) (prefixAt : Nat → ByteArray) : Except String ByteArray := do
  if !opts.onlyMatching then
    return ((buffer.fastAppend (prefixAt 0)).fastAppend line).push terminator
  if opts.invert then return buffer
  let mut out := buffer
  let mut cursor := 0
  for _ in [:line.size + 1] do
    let hit ← match opts.program with
      | some p => GrepPerl.search p line cursor true opts.wholeLine opts.wholeWord
      | none => pure (opts.firstPositive line cursor)
    let some (start, stop) := hit | break
    out := ((out.fastAppend (prefixAt start)).fastAppend (line.extract start stop)).push terminator
    cursor := stop
  return out

#guard
  let opts : GrepOptions := {
    mode := .fixed, ignoreCase := true, onlyMatching := true, byteOffset := true
    patterns := [{ bytes := "a".toUTF8 }, { bytes := "ab".toUTF8 }]
  }
  (opts.appendSelected "old\n".toUTF8 "xAbA".toUTF8 10
    (fun start => grepPrefix opts "" false 1 (8 + start))).toOption ==
      some "old\n9:Ab\n11:A\n".toUTF8
#guard
  let opts : GrepOptions := { mode := .fixed, invert := true, onlyMatching := true }
  (opts.selectRecord "x".toUTF8).toOption == some true &&
    (opts.appendSelected "old".toUTF8 "x".toUTF8 10 (fun _ => .empty)).toOption == some "old".toUTF8
#guard match GrepPerl.compile "a*".toUTF8 false with
  | .ok p =>
    let opts : GrepOptions := { mode := .perl, program := some p, onlyMatching := true }
    (opts.selectRecord "bb".toUTF8).toOption == some true &&
      (opts.appendSelected .empty "baaba".toUTF8 0 (fun _ => .empty)).toOption ==
        some "aa\x00a\x00".toUTF8
  | .error _ => false

private def grepProcess (opts : GrepOptions) (path label : String) (showName : Bool) :
    IO Bool := do
  if grepCanScanLiteral opts showName then
    if let [pattern] := opts.patterns then
      if !pattern.bytes.isEmpty then
        return ← grepProcessLiteral path pattern.bytes (if opts.zeroTerminated then 0 else 10)
  let mut reader ← grepOpen path (if opts.zeroTerminated then 0 else 10)
  let output ← IO.getStdout
  let mut buffer := ByteArray.empty
  let mut lineNumber := 0
  let mut byteOffset := 0
  let mut selected := 0
  repeat
    if opts.maxCount == some selected then break
    let (next, record) ← reader.next
    reader := next
    let some record := record | break
    lineNumber := lineNumber + 1
    let keep ← IO.ofExcept (opts.selectRecord record.bytes)
    if keep then
      selected := selected + 1
      if opts.quiet || opts.filesWithMatches || opts.filesWithoutMatch then break
      if !opts.count then
        buffer ← IO.ofExcept <| opts.appendSelected buffer record.bytes reader.terminator fun start =>
          grepPrefix opts label showName lineNumber (byteOffset + start)
        if buffer.size >= 64 * 1024 then
          output.write buffer
          buffer := ByteArray.empty
    byteOffset := byteOffset + record.bytes.size + 1
  if !opts.quiet && ((opts.filesWithMatches && selected > 0) ||
      (opts.filesWithoutMatch && selected == 0)) then
    buffer := (buffer.fastAppend label.toUTF8).push (if opts.nullNames then 0 else 10)
  if opts.count && !opts.quiet && !opts.filesWithMatches && !opts.filesWithoutMatch then
    buffer := buffer.fastAppend (grepPrefix opts label showName 0 0)
    buffer := buffer.fastAppend ((toString selected ++ "\n").toUTF8)
  if !buffer.isEmpty then output.write buffer
  output.flush
  return selected > 0

/-- Later file filters win. If none match, the first rule determines
whether nonmatching files were implicitly excluded or included. -/
private def grepAcceptFile (opts : GrepOptions) (path : String) : Bool := Id.run do
  if opts.fileRules.isEmpty then return true
  let name := (baseNameOf path).toUTF8
  let mut fallback := true
  for (includeFile, glob) in opts.fileRules do
    if glob.matches name then return includeFile
    fallback := !includeFile
  return fallback

private structure GrepResult where
  found : Bool := false
  hadError : Bool := false
  deriving Inhabited

/-- Only command-line symlinks are followed by -r. Under -R, keep
canonical ancestors per branch so aliases in sibling trees still work. -/
private partial def grepSearch (prog : String) (opts : GrepOptions)
    (path : System.FilePath) (root : Bool) (parents : List System.FilePath) :
    IO GrepResult := do
  let name := path.toString
  let label := if opts.operands.isEmpty && name.startsWith "./" then
    (name.drop 2).copy else grepLabel name
  try
    if opts.recurse && name != "-" then
      let md ← if root || opts.followLinks then path.metadata else path.symlinkMetadata
      if md.type == .dir then
        let base := (baseNameOf name).toUTF8
        if opts.excludeDirs.any (fun glob => glob.matches base) then return {}
        let mut stack := parents
        if opts.followLinks then
          let resolved ← IO.FS.realPath path
          if parents.contains resolved then
            if !opts.noMessages then reportError prog s!"{label}: warning: recursive directory loop"
            return {}
          stack := resolved :: parents
        let mut result : GrepResult := {}
        for child in ← path.readDir do
          -- FilePath.join unconditionally inserts a separator, including
          -- when a user supplied one at the end of the directory name.
          let next : System.FilePath := if name.endsWith "/" then
            name ++ child.fileName else child.path
          let hit ← grepSearch prog opts next false stack
          result := { found := result.found || hit.found, hadError := result.hadError || hit.hadError }
          if hit.found && opts.quiet then break
        return result
      if !root && md.type != .file then return {}
    if name != "-" && !grepAcceptFile opts name then return {}
    let showName := opts.showFilename.getD (!root || opts.operands.length > 1)
    return { found := ← grepProcess opts name label showName }
  catch error =>
    if !opts.noMessages then reportFileError prog label error
    return { hadError := true }

/-- Search records while keeping only one input record and a bounded output buffer. -/
def runGrep : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "grep [OPTION]... PATTERNS [FILE]..." args then
    return code
  let opts ← match grepParse args with
    | .ok opts => pure opts
    | .error message =>
        reportError prog message
        return exitUsage
  let mut opts := opts
  if opts.patterns.isEmpty && opts.patternFiles.isEmpty then
    match opts.operands with
    | [] =>
        reportError prog "missing search pattern"
        return exitUsage
    | pattern :: files =>
        opts := { opts with patterns := [{ bytes := pattern.toUTF8 }], operands := files }
  for path in opts.patternFiles do
    let data ← try
      if path == "-" then readStdinBytes else IO.FS.readBinFile path
    catch error =>
      reportFileError prog path error
      return exitUsage
    opts := { opts with patterns := opts.patterns ++ grepSplitPatterns data }
  opts := { opts with patterns := opts.patterns.flatMap fun pattern =>
    if pattern.bytes.isEmpty then [pattern] else grepSplitPatterns pattern.bytes }
  if opts.mode == .perl then
    match opts.patterns with
    | [] => pure ()
    | [pattern] =>
      match GrepPerl.compile pattern.bytes opts.ignoreCase with
      | .ok program => opts := { opts with program := some program }
      | .error why =>
        reportError prog why
        return exitUsage
    | _ =>
      reportError prog "the -P option only supports a single pattern"
      return exitUsage
  else if opts.mode != .fixed then
    let mut compiled : List GrepPattern := []
    for pattern in opts.patterns do
      let alternatives := grepAlternatives (opts.mode == .extended) pattern.bytes
      for alternative in alternatives do
        let regex ← match grepCompileRegex (opts.mode == .extended)
            (grepFoldBytes opts.ignoreCase alternative) with
          | .ok regex => pure regex
          | .error message =>
              reportError prog message
              return exitUsage
        compiled := { bytes := alternative, compiled := some regex } :: compiled
    opts := { opts with patterns := compiled.reverse }
  let paths := if opts.operands.isEmpty then [if opts.recurse then "." else "-"] else opts.operands
  let mut found := false
  let mut hadError := false
  for path in paths do
    let result ← grepSearch prog opts path true []
    found := found || result.found
    hadError := hadError || result.hadError
    if found && opts.quiet then return exitOk
  if hadError then return exitUsage
  return if found then exitOk else exitFail

/-- Standalone entry point for `grep`. -/
abbrev GrepApplet := AppletTag "grep" runGrep

end Lutils
