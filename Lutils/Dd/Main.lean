-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.Common
import Lutils.Shared.CopyFile
import Lutils.Shared.PipeReader

namespace Lutils
namespace Dd

open ByteUnits

-- The default dd record and the 'b' suffix both use a 512-byte block.
private def blockBytes : Nat := 512
private def maxRecordBytes : Nat := 16 * bytesPerMiB

structure Options where
  src : String := "-"
  dest : Option String := none
  bs : Option Nat := none
  ibs : Nat := blockBytes
  obs : Nat := blockBytes
  skip : Nat := 0
  seek : Option Nat := none
  count : Option Nat := none
  sync : Bool := false
  notrunc : Bool := false
  fullblock : Bool := false
  quiet : Bool := false
  noxfer : Bool := false

-- bs overrides both independent sizes, regardless of operand order.
def Options.inputSize (opts : Options) := opts.bs.getD opts.ibs
def Options.outputSize (opts : Options) := opts.bs.getD opts.obs
def Options.offset (opts : Options) := opts.seek.getD 0 * opts.outputSize

/-- Preserve exclusive creation for ordinary copies from stdin. -/
def Options.mayUpdate (opts : Options) : Bool :=
  opts.src != "-" || opts.seek.isSome || opts.notrunc

private def factor (s : String) : Option Nat := do
  let (digits, suffix) := s.toList.span Char.isDigit
  let n ← (String.ofList digits).toNat?
  let scale ← match suffix with
    | [] | ['c'] => some 1
    | ['w'] => some 2
    | ['b'] => some blockBytes
    | unit :: rest => do
      let units := "KMGTPE".toList
      let index := units.idxOf (if unit == 'k' then 'K' else unit)
      guard (index < units.length)
      let base ← match rest with
        | [] | ['i', 'B'] => some binaryStep
        | ['B'] => some decimalStep
        | _ => none
      pure (base ^ (index + 1))
  return n * scale

def quantity (s : String) : Option Nat := do
  let mut product := 1
  for part in s.splitOn "x" do
    product := product * (← factor part)
    guard (product < UInt64.size)
  return product

private def parseOperand (opts : Options) (arg : String) : Except String Options := do
  unless arg.contains '=' do throw s!"unsupported operand '{arg}'"
  let key := (arg.takeWhile (· != '=')).copy
  let value := (arg.drop (key.length + 1)).copy
  match key with
  | "if" => return { opts with src := value }
  | "of" => return { opts with dest := some value }
  | "bs" | "ibs" | "obs" | "skip" | "seek" | "count" =>
    let some n := quantity value | throw s!"invalid count '{arg}'"
    if key == "skip" then return { opts with skip := n }
    if key == "seek" then return { opts with seek := some n }
    if key == "count" then return { opts with count := some n }
    unless n > 0 && n ≤ maxRecordBytes do throw s!"block size must be 1 to {maxRecordBytes}"
    if key == "ibs" then return { opts with ibs := n }
    if key == "obs" then return { opts with obs := n }
    return { opts with bs := some n }
  | "conv" =>
    let mut out := opts
    for conversion in value.splitOn "," do
      match conversion with
      | "sync" => out := { out with sync := true }
      | "notrunc" => out := { out with notrunc := true }
      | _ => throw s!"unsupported conversion '{conversion}'"
    return out
  | "iflag" =>
    unless value == "fullblock" do throw s!"unsupported input flag '{value}'"
    return { opts with fullblock := true }
  | "status" =>
    unless value == "none" || value == "noxfer" do throw s!"unsupported status '{value}'"
    return { opts with quiet := value == "none", noxfer := value == "noxfer" }
  | _ => throw s!"unsupported operand '{arg}'"

def parse (args : List String) : Except String Options := do
  let opts ← args.foldlM parseOperand {}
  if opts.offset ≥ fileOffsetLimit then throw "output offset out of range"
  return opts

def syncBlock (size : Nat) (block : ByteArray) : ByteArray :=
  block ++ ByteArray.mk (Array.replicate (size - block.size) 0)

/-- Sync fills exactly one input record even when a short read precedes EOF. -/
theorem syncBlock_size (size : Nat) (block : ByteArray) (h : block.size ≤ size) :
    (syncBlock size block).size = size := by
  have pad : (ByteArray.mk (Array.replicate (size - block.size) (0 : UInt8))).size =
      size - block.size := Array.size_replicate
  rw [syncBlock, ByteArray.size_append, pad, Nat.add_sub_of_le h]

def sameFile (a b : CopyFile.Stat) : Bool := a.device == b.device && a.inode == b.inode

def safeOutput (source target : CopyFile.Stat) : Bool :=
  target.regular && target.links == 1 && !sameFile source target

theorem refuse_input_alias (source target : CopyFile.Stat)
    (device : source.device = target.device) (inode : source.inode = target.inode) :
    safeOutput source target = false := by
  simp [safeOutput, sameFile, device, inode]

#guard (parse ["bs=1K", "obs=7", "seek=3", "conv=sync,notrunc"]).toOption.any fun o =>
  o.inputSize == 1024 && o.offset == 3072 && o.sync && o.notrunc
#guard (parse []).toOption.any fun o => o.inputSize == 512 && o.outputSize == 512
#guard quantity "2b" == some 1024
#guard (parse ["bs=16MiB"]).toOption.any fun o => o.inputSize == 16777216
#guard (parse ["bs=16777217"]).toOption.isNone
#guard (parse ["of=out", "skip=1", "bs=2"]).toOption.any fun o => !o.mayUpdate
#guard (parse ["seek=1E", "obs=8"]).toOption.isNone
#guard (parse ["conv=sync,"]).toOption.isNone
#guard quantity "2x3kB" == some 6000 && quantity "4KiB" == some 4096
#guard (quantity "16EiB").isNone
#guard syncBlock 4 (ByteArray.mk #[255, 1]) == ByteArray.mk #[255, 1, 0, 0]

@[extern "lu_dd_open"] private opaque openOutput (path : @& String) (create : Bool) : IO UInt32
@[extern "lu_dd_position"] private opaque position (fd : UInt32) (bytes : UInt64) (trim : Bool) : IO Unit

/-- Count short reads as individual input records unless fullblock was requested. -/
private def readRecord (input : UInt32) (opts : Options) : IO ByteArray := do
  let mut block ← Descriptor.readOnce input opts.inputSize.toUInt32
  if !opts.fullblock || block.isEmpty then return block
  while block.size < opts.inputSize do
    let part ← Descriptor.readOnce input (opts.inputSize - block.size).toUInt32
    if part.isEmpty then break
    block := block.fastAppend part
  return block

/-- Emit complete output records and retain only the last incomplete one. -/
private def reblock (output : UInt32) (size : Nat) (pending block : ByteArray) : IO ByteArray := do
  let bytes := if pending.isEmpty then block else pending.fastAppend block
  if bytes.size < size then return bytes
  if bytes.size == size then
    CopyFile.writeChunk output bytes
    return ByteArray.empty
  let mut start := 0
  while start + size <= bytes.size do
    CopyFile.writeChunk output (bytes.extract start (start + size))
    start := start + size
  return bytes.extract start bytes.size

structure Stats where
  full : Nat := 0
  short : Nat := 0
  total : Nat := 0

def Stats.outputRecords (stats : Stats) (opts : Options) : Nat × Nat :=
  if opts.bs.isSome && !opts.sync then (stats.full, stats.short)
  else (stats.total / opts.outputSize, if stats.total % opts.outputSize == 0 then 0 else 1)

private def transfer (opts : Options) (input output : UInt32) : IO Stats := do
  let mut skip := opts.skip
  let mut stats : Stats := {}
  let mut pending := ByteArray.empty
  while skip != 0 || opts.count != some (stats.full + stats.short) do
    let block ← readRecord input opts
    if block.isEmpty then break
    if skip != 0 then
      skip := skip - 1
      continue
    let short := block.size < opts.inputSize
    let bytes := if opts.sync && short then syncBlock opts.inputSize block else block
    if opts.bs.isSome then CopyFile.writeChunk output bytes
    else pending ← reblock output opts.outputSize pending bytes
    stats := { full := stats.full + (if short then 0 else 1),
               short := stats.short + (if short then 1 else 0),
               total := stats.total + bytes.size }
  unless pending.isEmpty do CopyFile.writeChunk output pending
  return stats

private def copy (opts : Options) (input : UInt32) : IO Stats := do
  let source ← CopyFile.stat input
  if source.directory then throw (IO.userError "Is a directory")
  let some path := opts.dest | do
    if source.regular && sameFile source (← CopyFile.stat 1) then
      throw (IO.userError "input and output are the same file")
    if opts.offset != 0 then position 1 opts.offset.toUInt64 false
    return ← transfer opts input 1
  let mut before : Option CopyFile.Stat := none
  if opts.mayUpdate && (← (System.FilePath.mk path).pathExists) then
    let target ← CopyFile.statPath path false
    unless safeOutput source target do throw (IO.userError "unsafe output file")
    before := some target
  Descriptor.withFd (← openOutput path before.isNone) (checkClose := true) fun output => do
    if let some previous := before then
      let target ← CopyFile.stat output
      unless sameFile previous target && safeOutput source target do
        throw (IO.userError "output file changed while opening")
    position output opts.offset.toUInt64 (!opts.notrunc)
    transfer opts input output

end Dd

def runDd : Applet := fun prog args => do
  let usage := "dd [if=FILE] [of=FILE] [bs=N] [ibs=N] [obs=N] [skip=N] [seek=N] [count=N] " ++
    "[conv=sync,notrunc] [iflag=fullblock] [status=none|noxfer]"
  if let some code ← handleMetaFlags prog usage args then return code
  try
    let opts ← IO.ofExcept (Dd.parse args)
    let stats ← if opts.src == "-" then Dd.copy opts 0
      else Descriptor.withFd (← CopyFile.openInput opts.src false) (Dd.copy opts)
    unless opts.quiet do
      let (full, short) := stats.outputRecords opts
      IO.eprintln s!"{stats.full}+{stats.short} records in"
      IO.eprintln s!"{full}+{short} records out"
      unless opts.noxfer do IO.eprintln s!"{stats.total} bytes copied"
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `dd`. -/
abbrev DdApplet := AppletTag "dd" runDd

end Lutils
