-- SPDX-License-Identifier: Apache-2.0
import Lutils.Split.Options

namespace Lutils

/-- Exclusive end offset and bytes still needed for the current output file. -/
def splitByteSpan (size start remaining : Nat) : Nat × Nat :=
  let n := min remaining (size - start)
  (start + n, remaining - n)

/-- Each write advances within the chunk and exhausts the chunk or the file quota. -/
theorem splitByteSpan_spec (size start remaining : Nat) (inside : start < size)
    (positive : 0 < remaining) :
    let span := splitByteSpan size start remaining
    start < span.1 ∧ span.1 ≤ size ∧ span.1 - start + span.2 = remaining ∧
      (span.1 = size ∨ span.2 = 0) := by
  dsimp [splitByteSpan]
  omega

/-- A read boundary preserves the cut position and the remaining byte count. -/
theorem splitByteSpan_append (first second start remaining : Nat) (h : start ≤ first) :
    let a := splitByteSpan first start remaining
    let b := splitByteSpan second 0 a.2
    splitByteSpan (first + second) start remaining = (a.1 + b.1, b.2) := by
  simp only [splitByteSpan, Prod.mk.injEq]
  omega

namespace Split

/-- Return the end of this part in the chunk and the count still needed. -/
private def splitSpan (data : ByteArray) (start remaining : Nat) (separator : Option UInt8) :
    Nat × Nat := Id.run do
  let some byte := separator | return splitByteSpan data.size start remaining
  let mut left := remaining
  for h : i in [start:data.size] do
    if data[i] == byte then
      left := left - 1
      if left == 0 then return (i + 1, 0)
  return (data.size, left)

#guard splitSpan (ByteArray.mk #[0, 10, 255, 97]) 1 2 none == (3, 0)
#guard splitSpan (ByteArray.mk #[0, 10, 255, 97]) 1 2 (some 10) == (4, 1)
#guard splitSpan (ByteArray.mk #[0, 10, 255, 97]) 2 2 none == (4, 0)
#guard splitSpan (ByteArray.mk #[0, 10, 255, 97]) 3 2 none == (4, 1)
#guard splitSpan (ByteArray.mk #[0, 10, 0, 97]) 0 2 (some 0) == (3, 0)

private def openPart (opts : Options) (index : Nat) : IO IO.FS.Handle := do
  IO.FS.Handle.mk (← IO.ofExcept (opts.names.path index)) .writeNew

private def byCount (opts : Options) (readChunk : IO ByteArray) : IO Unit := do
  let separator := if opts.mode == .lines then some opts.separator else none
  let mut index := 0
  let mut remaining := opts.count
  let mut current : Option IO.FS.Handle := none
  repeat
    let data ← readChunk
    if data.isEmpty then break
    let mut start := 0
    while start < data.size do
      let out ← match current with
        | some handle => pure handle
        | none => openPart opts index
      let (stop, left) := splitSpan data start remaining separator
      out.write (data.extract start stop)
      out.flush
      start := stop
      if left == 0 then
        current := none
        index := index + 1
        remaining := opts.count
      else
        current := some out
        remaining := left

/-- Prefer the last whole record in the window. Split a longer record at the limit. -/
private def lineBytesEnd (data : ByteArray) (start limit : Nat) (sep : UInt8) : Nat := Id.run do
  let stop := min (start + limit) data.size
  let mut endPos := stop
  for h : i in [start:stop] do
    have hi : i < stop := h.2.1
    if data[i]'(by dsimp [stop] at hi; omega) == sep then endPos := i + 1
  return endPos

#guard lineBytesEnd "a\nbbb\n".toUTF8 0 4 10 == 2
#guard lineBytesEnd "a\nbbb\n".toUTF8 2 3 10 == 5

private def byLineBytes (opts : Options) (readChunk : IO ByteArray) : IO Unit := do
  let mut index := 0
  let mut pending := ByteArray.empty
  repeat
    let data ← readChunk
    pending := pending.fastAppend data
    let mut start := 0
    while start + opts.count ≤ pending.size do
      let stop := lineBytesEnd pending start opts.count opts.separator
      let out ← openPart opts index
      out.write (pending.extract start stop)
      out.flush
      index := index + 1
      start := stop
    if start > 0 then pending := pending.extract start pending.size
    if data.isEmpty then break
  if !pending.isEmpty then
    let out ← openPart opts index
    out.write pending
    out.flush

/-- Distribute each record to the next file, including records spanning multiple reads. -/
private def roundRobin (opts : Options) (readChunk : IO ByteArray) : IO Unit := do
  let mut outputs : Array IO.FS.Handle := #[]
  let mut index := 0
  repeat
    let data ← readChunk
    if data.isEmpty then break
    let mut start := 0
    while start < data.size do
      let out ← match outputs[index]? with
        | some handle => pure handle
        | none => openPart opts index
      if index == outputs.size then outputs := outputs.push out
      let (stop, left) := splitSpan data start 1 (some opts.separator)
      out.write (data.extract start stop)
      start := stop
      if left == 0 then index := (index + 1) % opts.count
  for out in outputs do out.flush
  unless opts.elide do
    for i in [outputs.size:opts.count] do discard (openPart opts i)

/-- An even division gives the first few chunks one extra byte each. -/
def chunkEnd (size count i : Nat) : Nat :=
  min i (size % count) + i * (size / count)

theorem chunkEnd_final (size count : Nat) (positive : 0 < count) :
    chunkEnd size count count = size := by
  rw [chunkEnd, Nat.min_eq_right (Nat.le_of_lt (Nat.mod_lt size positive)), Nat.mod_add_div]

theorem chunkEnd_step (size count i : Nat) :
    chunkEnd size count (i + 1) =
      chunkEnd size count i + size / count + (if i < size % count then 1 else 0) := by
  simp only [chunkEnd, Nat.add_mul, Nat.one_mul]
  split <;> omega

/-- With line chunks, the record starting before the boundary stays in this part. -/
private def chunkSpan (data : ByteArray) (start remaining : Nat) (sep : Option UInt8) :
    Nat × Bool := Id.run do
  if let some byte := sep then
    let scan := start + (remaining - 1)
    for h : i in [scan:data.size] do
      if data[i] == byte then return (i + 1, true)
    return (data.size, false)
  let (stop, left) := splitByteSpan data.size start remaining
  return (stop, left == 0)

private def byNumber (opts : Options) (size : Nat) (readChunk : IO ByteArray) : IO Unit := do
  let sep := if opts.mode == .lineChunks then some opts.separator else none
  let mut data := ByteArray.empty
  let mut start := 0
  let mut written := 0
  let mut index := 0
  for i in [:opts.count] do
    if opts.elide && written == size then break
    let target := chunkEnd size opts.count (i + 1)
    if opts.elide && written >= target then continue
    let out ← openPart opts index
    index := index + 1
    if written < target then
      repeat
        if start == data.size then
          data ← readChunk
          start := 0
          if data.isEmpty then break
        let (stop, done) := chunkSpan data start (target - written) sep
        out.write (data.extract start stop)
        written := written + (stop - start)
        start := stop
        if done then break
    out.flush

/-- Size-based chunks need a length before the first cut. Spool unknown-length
inputs privately so a pipe of any size can be processed with bounded memory. -/
private def sizedInput (opts : Options) (readChunk : IO ByteArray) : IO Unit := do
  if opts.input != "-" then
    let metadata ← (System.FilePath.mk opts.input).metadata
    if metadata.type == .file && metadata.byteSize > 0 then
      return ← byNumber opts metadata.byteSize.toNat readChunk
  IO.FS.withTempDir fun dir => do
    let path := dir / "input"
    let spool ← IO.FS.Handle.mk path .writeNew
    let mut size := 0
    repeat
      let data ← readChunk
      if data.isEmpty then break
      spool.write data
      size := size + data.size
    spool.flush
    byNumber opts size (← operandChunkReader path.toString .sixtyFourKiB)

def run (opts : Options) : IO Unit := do
  let readChunk ← operandChunkReader opts.input .sixtyFourKiB
  match opts.mode with
  | .lines | .bytes => byCount opts readChunk
  | .lineBytes => byLineBytes opts readChunk
  | .roundRobin => roundRobin opts readChunk
  | .chunks | .lineChunks => sizedInput opts readChunk

end Split

def runSplit : Applet := fun prog args => do
  let usage := "split [-b SIZE|-l N|-C SIZE|-n CHUNKS] [-t SEP] [-a N] [-d|-x] [-e] [FILE [PREFIX]]"
  if let some code ← handleMetaFlags prog usage args then return code
  try
    Split.run (← IO.ofExcept (Split.parse args))
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `split`. -/
abbrev SplitApplet := AppletTag "split" runSplit

end Lutils
