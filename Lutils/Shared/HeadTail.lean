-- SPDX-License-Identifier: Apache-2.0
/- Shared head/tail support. -/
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
  | "b" => some 512
  | "k" | "K" | "kiB" | "KiB" => some 1024
  | "kB" | "KB" => some 1000
  | "M" | "MiB" | "m" => some (1024 * 1024)
  | "MB" => some (1000 * 1000)
  | "G" | "GiB" | "g" => some (1024 * 1024 * 1024)
  | "GB" => some (1000 * 1000 * 1000)
  | "T" | "TiB" | "t" => some (1024 * 1024 * 1024 * 1024)
  | "TB" => some (1000 * 1000 * 1000 * 1000)
  | _ => none

/-- The three distinct forms of a `head`/`tail` count. -/
inductive SliceCount where
  | plain (value : Nat)
  | negative (value : Nat)
  | plus (value : Nat)

/-- Parse a `head`/`tail`-style count such as `10`, `+3`, `-5`, or `2K`. -/
def parseCount (prog usage valueDesc : String) (s : String) :
    IO (Except UInt32 SliceCount) := do
  let rest :=
    if s.startsWith "+" || s.startsWith "-" then String.ofList (s.toList.drop 1)
    else s
  let digits := String.ofList (rest.toList.takeWhile (·.isDigit))
  let suffix := String.ofList (rest.toList.dropWhile (·.isDigit))
  match digits.toNat?, sizeSuffixMultiplier suffix with
  | some n, some mult =>
      let value := n * mult
      return .ok (if s.startsWith "+" then .plus value
                  else if s.startsWith "-" then .negative value
                  else .plain value)
  | _, _ =>
      reportError prog s!"invalid {valueDesc}: '{s}'"
      IO.eprintln s!"Usage: {usage}"
      return .error exitFail

/-- The last count option determines the unit used by `head` or `tail`. -/
inductive HeadTailMode where
  | lines (count : SliceCount)
  | bytes (count : SliceCount)

/-- Parse the obsolete `head -NUM[bck]` byte-count syntax. -/
def obsoleteHeadByteCount? (arg : String) : Option Nat := do
  match arg.toList with
  | '-' :: rest =>
      let (digits, suffix) := rest.span Char.isDigit
      if digits.isEmpty then none
      else
        let count ← (String.ofList digits).toNat?
        let multiplier ← match suffix with
          | ['b'] => some 512
          | ['k'] => some 1024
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

/-- Parse `head`/`tail` arguments. Supports `-n NUM`, `-c NUM`, the combined
`-nNUM` forms, long options, and the obsolete `-NUM` line count. -/
def parseHeadTail (kind : HeadTailKind) (prog : String) (args : List String) :
    IO (Except UInt32 HeadTailOpts) := do
  let usage := s!"{prog} [OPTION]... [FILE]..."
  let mut opts : HeadTailOpts := {}
  let mut filesRev : List String := []
  let arr := args.toArray
  let mut i := 0
  let mut stopOpts := false
  while i < arr.size do
    let some a := arr[i]? | break
    i := i + 1
    let obsoleteByteCount := if kind == .head then obsoleteHeadByteCount? a else none
    if stopOpts then
      filesRev := a :: filesRev
    else if a == "--" then
      stopOpts := true
    else if a == "-q" || a == "--quiet" || a == "--silent" then
      opts := { opts with quiet := true, verbose := false }
    else if a == "-v" || a == "--verbose" then
      opts := { opts with verbose := true, quiet := false }
    else if a == "-z" || a == "--zero-terminated" then
      opts := { opts with zeroTerminated := true }
    else if a == "-n" || a == "--lines" then
      let some value := arr[i]? | do
        reportError prog s!"option requires an argument -- 'n'"
        return .error exitFail
      match ← parseCount prog usage "number of lines" value with
      | .error code => return .error code
      | .ok count => opts := { opts with mode := .lines count }
      i := i + 1
    else if a.startsWith "--lines=" then
      let v := String.ofList (a.toList.drop "--lines=".length)
      match ← parseCount prog usage "number of lines" v with
      | .error code => return .error code
      | .ok count => opts := { opts with mode := .lines count }
    else if a.startsWith "-n" && a.length > 2 then
      let v := String.ofList (a.toList.drop 2)
      match ← parseCount prog usage "number of lines" v with
      | .error code => return .error code
      | .ok count => opts := { opts with mode := .lines count }
    else if a == "-c" || a == "--bytes" then
      let some value := arr[i]? | do
        reportError prog s!"option requires an argument -- 'c'"
        return .error exitFail
      match ← parseCount prog usage "number of bytes" value with
      | .error code => return .error code
      | .ok count => opts := { opts with mode := .bytes count }
      i := i + 1
    else if a.startsWith "--bytes=" then
      let v := String.ofList (a.toList.drop "--bytes=".length)
      match ← parseCount prog usage "number of bytes" v with
      | .error code => return .error code
      | .ok count => opts := { opts with mode := .bytes count }
    else if a.startsWith "-c" && a.length > 2 then
      let v := String.ofList (a.toList.drop 2)
      match ← parseCount prog usage "number of bytes" v with
      | .error code => return .error code
      | .ok count => opts := { opts with mode := .bytes count }
    else if a == "-f" || a == "--follow" then
      reportError prog "option -f/--follow is not supported yet"
      return .error exitFail
    else if let some count := obsoleteByteCount then
      opts := { opts with mode := .bytes (.plain count) }
    else if a.startsWith "-" && a.length > 1 && a != "-" &&
        (a.toList.drop 1).all (·.isDigit) then
      -- Obsolete `head -5` form.
      match (String.ofList (a.toList.drop 1)).toNat? with
      | some n => opts := { opts with mode := .lines (.plain n) }
      | none =>
          reportError prog s!"invalid option -- '{a}'"
          return .error exitFail
    else if a.startsWith "-" && a.length > 1 && a != "-" then
      reportError prog s!"invalid option -- '{a}'"
      IO.eprintln s!"Usage: {usage}"
      return .error exitFail
    else
      filesRev := a :: filesRev
  opts := { opts with files := filesRev.reverse }
  return .ok opts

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
  let chunkSize := 64 * 1024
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
      let readChunk ← operandChunkReader path ⟨8 * 1024, by native_decide⟩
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
  match ← parseHeadTail kind prog args with
  | .error code => return code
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
            let name := if file == "-" then "standard input" else file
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
