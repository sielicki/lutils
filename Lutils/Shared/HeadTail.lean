-- SPDX-License-Identifier: Apache-2.0
/- Shared head/tail support. -/
import Batteries.Data.Except
import Lutils.Shared.ByteUnits
import Lutils.Shared.Common

namespace Lutils

inductive HeadTailKind where
  | head
  | tail
  deriving BEq

/-- Size suffixes for `head`, `tail`, and `cmp`. Both `k` and `K` use the
decimal multiplier with `B` and the binary multiplier alone or with `iB`. -/
def sizeSuffixMultiplier (suffix : String) : Option Nat :=
  match suffix with
  | "" => some 1
  | "b" => some ByteUnits.blockBytes
  | "k" | "K" | "kiB" | "KiB" => some ByteUnits.bytesPerKiB
  | "kB" | "KB" => some ByteUnits.bytesPerKB
  | "M" | "MiB" | "m" => some ByteUnits.bytesPerMiB
  | "MB" => some ByteUnits.bytesPerMB
  | "G" | "GiB" | "g" => some ByteUnits.bytesPerGiB
  | "GB" => some ByteUnits.bytesPerGB
  | "T" | "TiB" | "t" => some ByteUnits.bytesPerTiB
  | "TB" => some ByteUnits.bytesPerTB
  | _ => none

#guard ["b", "k", "KB", "MiB", "GB", "TiB", "TB"].map sizeSuffixMultiplier ==
  [some 512, some 1024, some 1000, some 1048576, some 1000000000,
   some 1099511627776, some 1000000000000]

/-- The three distinct forms of a `head`/`tail` count. -/
inductive SliceCount where
  | plain (value : Nat)
  | negative (value : Nat)
  | plus (value : Nat)
  deriving DecidableEq

inductive HeadTailError where
  | missing (flag : Char)
  | invalidCount (unit value : String)
  | invalidOption (arg : String)
  | follow
  deriving DecidableEq

/-- Parse a count once, keeping its sign separate from the scaled magnitude. -/
def parseCount (unit s : String) : Except HeadTailError SliceCount :=
  let (wrap, rest) := match s.toList with
    | '+' :: xs => (SliceCount.plus, xs)
    | '-' :: xs => (SliceCount.negative, xs)
    | xs => (SliceCount.plain, xs)
  let (digits, suffix) := rest.span Char.isDigit
  match (String.ofList digits).toNat?, sizeSuffixMultiplier (String.ofList suffix) with
  | some n, some mult => .ok (wrap (n * mult))
  | _, _ => .error (.invalidCount unit s)

/-- The last count option determines the unit used by `head` or `tail`. -/
inductive HeadTailMode where
  | lines (count : SliceCount)
  | bytes (count : SliceCount)
  deriving DecidableEq

/-- Parse the obsolete `head -NUM[bck]` byte-count syntax. -/
def obsoleteHeadByteCount? (arg : String) : Option Nat := do
  match arg.toList with
  | '-' :: rest =>
      let (digits, suffix) := rest.span Char.isDigit
      if digits.isEmpty then none
      else
        let count ← (String.ofList digits).toNat?
        let multiplier ← match suffix with
          | ['b'] => some ByteUnits.blockBytes
          | ['k'] => some ByteUnits.bytesPerKiB
          | ['c'] => some 1
          | _ => none
        some (count * multiplier)
  | _ => none

/-- Options shared by `head` and `tail`. -/
structure HeadTailOpts where
  mode : HeadTailMode := .lines (.plain 10)
  quiet : Bool := false
  verbose : Bool := false
  zeroTerminated : Bool := false
  files : List String := []
  deriving DecidableEq

private def countMode (flag : Char) (s : String) : Except HeadTailError HeadTailMode :=
  if flag == 'n' then HeadTailMode.lines <$> parseCount "lines" s
  else HeadTailMode.bytes <$> parseCount "bytes" s

/-- Attaching a unit never masks or changes the count parser's diagnostic. -/
theorem countMode_error (flag : Char) (s : String) (err : HeadTailError) :
    countMode flag s = .error err ↔
      parseCount (if flag == 'n' then "lines" else "bytes") s = .error err := by
  unfold countMode
  cases (flag == 'n') <;> simp

/-- Stop at the first option that may take a value. In particular, everything
after `n` or `c` belongs to that count, even if it looks like another flag. -/
private def headTailFlags (opts : HeadTailOpts) : List Char → HeadTailOpts × List Char
  | [] => (opts, [])
  | c :: cs =>
    if c = 'q' then headTailFlags { opts with quiet := true, verbose := false } cs
    else if c = 'v' then headTailFlags { opts with verbose := true, quiet := false } cs
    else if c = 'z' then headTailFlags { opts with zeroTerminated := true } cs
    else (opts, c :: cs)

/-- No cluster of header and delimiter flags can change an earlier count or file list. -/
theorem headTailFlags_preserve (opts : HeadTailOpts) (chars : List Char) :
    (headTailFlags opts chars).1.mode = opts.mode ∧ (headTailFlags opts chars).1.files = opts.files := by
  induction chars generalizing opts with
  | nil => exact ⟨rfl, rfl⟩
  | cons c cs ih =>
    by_cases hq : c = 'q'
    · subst c
      exact ih { opts with quiet := true, verbose := false }
    by_cases hv : c = 'v'
    · subst c
      exact ih { opts with verbose := true, quiet := false }
    by_cases hz : c = 'z'
    · subst c
      exact ih { opts with zeroTerminated := true }
    simp [headTailFlags, hq, hv, hz]

/-- Accumulate files in reverse until the first option terminator. -/
def parseHeadTail (kind : HeadTailKind) (args : List String) : Except HeadTailError HeadTailOpts :=
  go {} args
where
  go (opts : HeadTailOpts) : List String → Except HeadTailError HeadTailOpts
    | [] => .ok { opts with files := opts.files.reverse }
    | "--" :: rest => .ok { opts with files := opts.files.reverse ++ rest }
    | a :: rest => do
      if !a.startsWith "-" || a == "-" then
        go { opts with files := a :: opts.files } rest
      else if a.startsWith "--lines=" then
        go { opts with mode := ← countMode 'n' (a.drop "--lines=".length).copy } rest
      else if a.startsWith "--bytes=" then
        go { opts with mode := ← countMode 'c' (a.drop "--bytes=".length).copy } rest
      else
        let flags := match a with
          | "--quiet" | "--silent" => ['q']
          | "--verbose" => ['v']
          | "--zero-terminated" => ['z']
          | "--lines" => ['n']
          | "--bytes" => ['c']
          | "--follow" => ['f']
          | _ => (a.drop 1).copy.toList
        let (opts, suffix) := headTailFlags opts flags
        match suffix with
        | [] => go opts rest
        | ['f'] => throw .follow
        | flag :: value =>
          if flag == 'n' || flag == 'c' then
            if value.isEmpty then
              let raw :: more := rest | throw (.missing flag)
              go { opts with mode := ← countMode flag raw } more
            else
              go { opts with mode := ← countMode flag (String.ofList value) } rest
          else if let some n := (if kind == .head then obsoleteHeadByteCount? a else none) then
            go { opts with mode := .bytes (.plain n) } rest
          else
            let some n := (a.drop 1).copy.toNat? | throw (.invalidOption a)
            go { opts with mode := .lines (.plain n) } rest

theorem parseHeadTail_literal (kind : HeadTailKind) (files : List String) :
    parseHeadTail kind ("--" :: files) = .ok { files } := by
  simp [parseHeadTail, parseHeadTail.go]

#guard parseHeadTail .head ["-n", "2", "-c+1KiB", "--", "-f"] =
  .ok { mode := .bytes (.plus 1024), files := ["-f"] }
#guard parseHeadTail .tail ["--lines=-2", "-q", "-v"] =
  .ok { mode := .lines (.negative 2), verbose := true }
#guard parseHeadTail .head ["file", "-qzvn1", "--", "-zv"] =
  .ok { mode := .lines (.plain 1), verbose := true, zeroTerminated := true, files := ["file", "-zv"] }
#guard parseHeadTail .tail ["-vzqc", "+2", "-"] =
  .ok { mode := .bytes (.plus 2), quiet := true, zeroTerminated := true, files := ["-"] }
#guard parseHeadTail .head ["-zn1v"] = .error (.invalidCount "lines" "1v")
#guard parseHeadTail .tail ["-zvn"] = .error (.missing 'n')
#guard parseHeadTail .tail ["-zX"] = .error (.invalidOption "-zX")
#guard parseHeadTail .head ["-5b"] = .ok { mode := .bytes (.plain 2560) }
#guard parseHeadTail .tail ["-5b"] = .error (.invalidOption "-5b")
#guard parseHeadTail .head ["--bytes="] = .error (.invalidCount "bytes" "")
#guard parseHeadTail .tail ["-n"] = .error (.missing 'n')

private def HeadTailError.report (prog usage : String) (err : HeadTailError) : IO UInt32 := do
  match err with
  | .missing flag => reportError prog s!"option requires an argument -- '{flag}'"
  | .follow => reportError prog "option -f/--follow is not supported yet"
  | .invalidCount unit value =>
    reportError prog s!"invalid number of {unit}: '{value}'"
    IO.eprintln s!"Usage: {usage}"
  | .invalidOption arg =>
    reportError prog s!"invalid option -- '{arg}'"
    IO.eprintln s!"Usage: {usage}"
  return exitFail

/-- Select through the requested delimiter and carry the remaining count
to the next chunk. A delimiter at the very end can also finish the read. -/
private def headLineChunk (data : ByteArray) (delimiter : UInt8) (n : Nat) :
    ByteArray × Nat := Id.run do
  if n == 0 then return (ByteArray.empty, 0)
  let mut remaining := n
  for h : i in [:data.size] do
    if data[i] == delimiter then
      remaining := remaining - 1
      if remaining == 0 then return (data.extract 0 (i + 1), 0)
  return (data, remaining)

/-- The first `n` delimiter-terminated lines, or all bytes if fewer occur. -/
def headLinePrefix (data : ByteArray) (delimiter : UInt8) (n : Nat) : ByteArray :=
  (headLineChunk data delimiter n).1

/-- The last `n` lines, scanning backward without storing every line end. -/
def tailLineSuffix (data : ByteArray) (delimiter : UInt8) (n : Nat) : ByteArray := Id.run do
  if n == 0 then return ByteArray.empty
  let mut seen := 0
  for h : i in [:data.size] do
    let j := data.size - (i + 1)
    have hj : j < data.size := by
      have hi : i < data.size := h.upper
      omega
    -- The final delimiter closes the final line; it is not an extra line.
    if j + 1 != data.size && data[j] == delimiter then
      seen := seen + 1
      if seen == n then
        return data.extract (j + 1) data.size
  return data

/-- Select a head or tail slice of `data` per `opts`. -/
def sliceHeadTail (kind : HeadTailKind) (opts : HeadTailOpts) (data : ByteArray) : ByteArray := Id.run do
  match opts.mode with
  | .bytes count =>
      let size := data.size
      if kind == .head then
        match count with
        | .plain n | .plus n => data.extract 0 (min size n)
        | .negative n => data.extract 0 (size - min size n)
      else
        match count with
        | .plus n => data.extract (min size (n - 1)) size
        | .plain n | .negative n => data.extract (size - min size n) size
  | .lines count =>
      let delimiter : UInt8 := if opts.zeroTerminated then 0 else 10
      match kind, count with
      | .head, .plain n | .head, .plus n =>
          return headLinePrefix data delimiter n
      | .tail, .plain n | .tail, .negative n =>
          return tailLineSuffix data delimiter n
      | _, _ => pure ()
      let mut ends : Array Nat := #[]
      -- The loop binder supplies `i < data.size`, so reading each byte needs
      -- neither an Option allocation nor a bounds check.
      for h : i in [:data.size] do
        if data[i] == delimiter then
          ends := ends.push (i + 1)
      if data.size > 0 && ends.back? != some data.size then
        ends := ends.push data.size
      let total := ends.size
      let boundary (n : Nat) : Nat :=
        if n == 0 then 0 else (ends[n - 1]?).getD data.size
      if kind == .head then
        let selected := match count with
          | .plain n | .plus n => min total n
          | .negative n => total - min total n
        data.extract 0 (boundary selected)
      else
        let selected := match count with
          | .plus n => min total (n - 1)
          | .plain n | .negative n => total - min total n
        data.extract (boundary selected) data.size

/-- Copy the prefix in bounded reads. Lean uses fread, which can block
until the entire request is filled. For stdin and special files we can
safely request at most as many bytes as there are records left, since
every byte might be a delimiter. This also preserves input for later "-". -/
private def streamHead (input : IO.FS.Stream) (regular : Bool) (count : Nat)
    (delimiter : Option UInt8) : IO Unit := do
  let output ← IO.getStdout
  let mut remaining := count
  let chunkSize := ByteChunkSize.sixtyFourKiB.value.toNat
  while remaining > 0 do
    let size := if regular && delimiter.isSome then chunkSize else min chunkSize remaining
    let data ← input.read size.toUSize
    if data.isEmpty then break
    match delimiter with
    | none =>
        output.write data
        remaining := remaining - data.size
    | some byte =>
        let (selected, rest) := headLineChunk data byte remaining
        output.write selected
        remaining := rest
  output.flush

/-- Open before printing the header, including for zero counts. -/
private def preparePrefix (path : String) (count : Nat)
    (delimiter : Option UInt8) : IO (IO Unit) := do
  if path == "-" then
    return streamHead (← IO.getStdin) false count delimiter
  let file : System.FilePath := path
  let metadata ← file.metadata
  if metadata.type == .dir then throw (IO.userError "Is a directory")
  let handle ← IO.FS.Handle.mk file .read
  return streamHead (IO.FS.Stream.ofHandle handle) (metadata.type == .file) count delimiter

/-- For tail +N, skip N - 1 bytes or delimiters, then forward each chunk
without waiting for EOF. An unterminated record can span many chunks. -/
private def streamTailFrom (readChunk : IO ByteArray) (count : Nat)
    (delimiter : Option UInt8) : IO Unit := do
  let mut remaining := count - 1
  repeat
    let data ← readChunk
    if data.isEmpty then break
    if remaining == 0 then
      writeStdout data
    else
      let (start, rest) := match delimiter with
        | none => (min remaining data.size, remaining - data.size)
        | some byte =>
            let (skipped, left) := headLineChunk data byte remaining
            (skipped.size, left)
      remaining := rest
      if start < data.size then writeStdout (data.extract start data.size)

private def prepareHeadTail (kind : HeadTailKind) (opts : HeadTailOpts) (path : String) :
    IO (IO Unit) := do
  match kind, opts.mode with
  | .head, .bytes (.plain n) | .head, .bytes (.plus n) =>
      preparePrefix path n none
  | .head, .lines (.plain n) | .head, .lines (.plus n) =>
      preparePrefix path n (some (if opts.zeroTerminated then 0 else 10))
  | .tail, .bytes (.plus n) | .tail, .lines (.plus n) =>
      let readChunk ← operandChunkReader path .eightKiB
      let delimiter : Option UInt8 := match opts.mode with
        | .bytes _ => none
        | .lines _ => some (if opts.zeroTerminated then 0 else 10)
      return streamTailFrom readChunk n delimiter
  | _, _ =>
      let data ← readOperandBytes path
      return writeStdout (sliceHeadTail kind opts data)

def runHeadTail (kind : HeadTailKind) : Applet := fun prog args => do
  let usage := s!"{prog} [OPTION]... [FILE]..."
  if let some code ← handleMetaFlags prog usage args then return code
  match parseHeadTail kind args with
  | .error err => err.report prog usage
  | .ok opts =>
      let files := operandsOrStdin opts.files
      let showHeaders := opts.verbose || (files.length > 1 && !opts.quiet)
      let mut status := exitOk
      let mut first := true
      for file in files do
        try
          let emit ← prepareHeadTail kind opts file
          if showHeaders then
            if !first then putStr "\n"
            let name := if file == "-" then "'standard input'" else file
            putStr s!"==> {name} <==\n"
          first := false
          emit
        catch e =>
          if isBrokenPipe e then
            return exitOk
          reportFileError prog file e
          status := exitFail
      return status

end Lutils
