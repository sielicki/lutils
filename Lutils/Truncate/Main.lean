-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.Cli
import Lutils.Shared.Common
import Lutils.Shared.RoundUp

namespace Lutils

/-- The callback uses metadata from the same descriptor that will be resized. -/
@[extern "lu_truncate"] private opaque resizeFile (path : @& String)
    (size : @& (Nat → Int → Option UInt64)) (noCreate : Bool) : IO Unit

namespace Truncate

inductive Mode where
  | absolute | extend | shrink | atMost | atLeast | roundDown | roundUp
  deriving DecidableEq, BEq

structure Size where
  mode : Mode
  value : Nat
  deriving DecidableEq

structure Request where
  size : Size
  noCreate : Bool
  files : List String
  reference : Option String := none
  ioBlocks : Bool := false
  deriving DecidableEq

def checkedSize (n : Nat) : Option UInt64 :=
  if n < 2 ^ 63 then some n.toUInt64 else none

/-- Both parsed quantities and final lengths must fit a signed offset without wrapping. -/
theorem checkedSize_iff (n : Nat) (size : UInt64) :
    checkedSize n = some size ↔ n = size.toNat ∧ n < 2 ^ 63 := by
  unfold checkedSize
  split
  next fits =>
    have exactSize : n.toUInt64.toNat = n :=
      Nat.mod_eq_of_lt (Nat.lt_trans fits (show 2 ^ 63 < 2 ^ 64 by decide))
    simp only [Option.some.injEq, ← UInt64.toNat_inj, exactSize, fits, and_true]
  next large => simp [large]

def parseSize (raw : String) : Except String UInt64 :=
  match raw.toNat? with
  | none => .error "expected an absolute byte count"
  | some n =>
    match checkedSize n with
    | none => .error "byte count out of range"
    | some size => .ok size

theorem parseSize_iff (raw : String) (size : UInt64) :
    parseSize raw = .ok size ↔ raw.toNat? = some size.toNat ∧ size.toNat < 2 ^ 63 := by
  cases h : raw.toNat? with
  | none => simp [parseSize, h]
  | some n =>
    have eq : parseSize raw = .ok size ↔ checkedSize n = some size := by
      cases h' : checkedSize n <;> simp [parseSize, h, h']
    rw [eq, checkedSize_iff, Option.some.injEq]
    omega

private def multiplier : List Char → Option Nat
  | [] => some 1
  | c :: suffix => do
    let units := "KMGTPEZYRQ".toList
    let index := units.idxOf (if c == 'k' then 'K' else c)
    if index == units.length then none
    let base : Nat ← match suffix with
      | [] | ['i', 'B'] => some 1024
      | ['B'] => some 1000
      | _ => none
    return base ^ (index + 1)

def parseAdjustment (raw : String) : Except String Size := do
  let (mode, rest) := match raw.toList.dropWhile Char.isWhitespace with
    | '+' :: cs => (Mode.extend, cs)
    | '-' :: cs => (Mode.shrink, cs)
    | '<' :: cs => (Mode.atMost, cs)
    | '>' :: cs => (Mode.atLeast, cs)
    | '/' :: cs => (Mode.roundDown, cs)
    | '%' :: cs => (Mode.roundUp, cs)
    | cs => (Mode.absolute, cs)
  let (digits, suffix) := rest.span Char.isDigit
  let some scale := multiplier suffix | throw s!"invalid size: '{raw}'"
  let count ← parseSize (if digits.isEmpty && !suffix.isEmpty then "1" else String.ofList digits)
  let value := count.toNat * scale
  if value ≥ 2 ^ 63 then throw "byte count out of range"
  if value == 0 && (mode == .roundDown || mode == .roundUp) then
    throw "multiple must be nonzero"
  return ⟨mode, value⟩

def Mode.adjust (mode : Mode) (base value : Nat) : Nat :=
  match mode with
  | .absolute => value
  | .extend => base + value
  | .shrink => base - value
  | .atMost => min base value
  | .atLeast => max base value
  | .roundDown => base / value * value
  | .roundUp => ceilDiv base value * value

theorem roundUp_bounds (base value : Nat) (positive : 0 < value) :
    base ≤ Mode.roundUp.adjust base value ∧ Mode.roundUp.adjust base value < base + value :=
  ceilDiv_bounds base positive

/-- Scale the adjustment only. A reference replaces the starting length, in bytes. -/
def Size.resolve (s : Size) (ioBlocks : Bool) (reference : Option Nat)
    (current : Nat) (block : Int) : Option UInt64 := do
  let unit := if ioBlocks then (if block > 0 then block.toNat else 512) else 1
  let amount := s.value * unit
  if amount ≥ 2 ^ 63 then none
  checkedSize (s.mode.adjust (reference.getD current) amount)

/-- Split only short flag clusters, keeping option arguments and literal names intact. -/
private def expandFlags (args : List String) : List String := Id.run do
  let mut words := #[]
  let mut value := false
  let mut literal := false
  for arg in args do
    if value || literal then
      words := words.push arg
      value := false
    else if arg.startsWith "--" || !arg.startsWith "-" || arg == "-" then
      words := words.push arg
      literal := arg == "--"
      value := arg == "--size" || arg == "--reference"
    else
      let (flags, tail) := arg.toList.tail.span (fun c => c == 'c' || c == 'o')
      if tail.head? == some '-' then
        words := words.push arg
      else
        for flag in flags do words := words.push ("-" ++ String.singleton flag)
        if !tail.isEmpty then
          let option := "-" ++ String.ofList tail
          words := words.push option
          value := option == "-s" || option == "-r"
  return words.toList

open scoped TextApplet in
def parseArgs (args : List String) : Except String Request := do
  let opts ← cli% (expandFlags args) ["-c", "--no-create", "-o", "--io-blocks",
    "-r" : required, "--reference" : required, "-s" : required, "--size" : required]
  let mut size : Option Size := none
  let mut reference : Option String := none
  for (key, raw) in opts.options.reverse do
    if key == "-s" || key == "--size" then size := some (← parseAdjustment raw)
    else reference := some raw
  let ioBlocks := opts.has "-o" || opts.has "--io-blocks"
  if size.isNone && ioBlocks then throw "--io-blocks requires --size"
  if size.isNone && reference.isNone then throw "expected --size or --reference"
  let adjustment := size.getD ⟨.extend, 0⟩
  if reference.isSome && adjustment.mode == .absolute then
    throw "--reference requires a relative --size"
  if opts.operands.isEmpty then throw "expected file operands"
  return ⟨adjustment, opts.has "-c" || opts.has "--no-create", opts.operands, reference, ioBlocks⟩

#guard parseArgs ["-s", "0", "file"] =
  .ok { size := ⟨.absolute, 0⟩, noCreate := false, files := ["file"] }
#guard parseArgs ["-c", "-s", "2", "missing"] =
  .ok { size := ⟨.absolute, 2⟩, noCreate := true, files := ["missing"] }
#guard parseArgs ["-s", "04", "a", "--no-create", "b"] =
  .ok { size := ⟨.absolute, 4⟩, noCreate := true, files := ["a", "b"] }
#guard parseArgs ["-s", "1", "-c"] = .error "expected file operands"
#guard parseArgs ["-s", "1", "a", "-x"] = .error "unsupported option: '-x'"
#guard parseArgs ["-s", "-1"] = .error "expected file operands"
#guard parseSize "9223372036854775807" = .ok 9223372036854775807
#guard parseSize "9223372036854775808" = .error "byte count out of range"
#guard parseSize "18446744073709551617" = .error "byte count out of range"
#guard parseArgs ["-cos+2", "--reference=src", "--", "-s2"] =
  .ok ⟨⟨.extend, 2⟩, true, ["-s2"], some "src", true⟩
#guard (parseArgs ["-c-", "-s2", "file"]).toOption.isNone
#guard (parseArgs ["-r", "src", "-s1", "dst"]).toOption.isNone
#guard (parseArgs ["-o", "-rsrc", "dst"]).toOption.isNone
#guard (parseAdjustment "%0").toOption.isNone
#guard (parseAdjustment "/0").toOption.isNone
#guard (parseAdjustment "8EiB").toOption.isNone
#guard (parseAdjustment "1Kx").toOption.isNone
#guard (Size.mk .extend 1).resolve false none (2 ^ 63 - 1) 4096 == none
#guard (Size.mk .shrink (2 ^ 60)).resolve true none 4 4096 == none
#guard (Size.mk .extend 2).resolve true (some 3) 5 4096 == some 8195

end Truncate

/-- Read a reference once, before any output can change it. -/
def runTruncate : Applet := fun prog args => do
  let usage := "truncate [-co] [-r FILE] [-s SIZE] FILE..."
  if let some code ← handleMetaFlags prog usage args then return code
  let request ← match Truncate.parseArgs args with
    | .ok request => pure request
    | .error msg =>
        reportError prog msg
        return exitFail
  let mut reference : Option Nat := none
  if let some path := request.reference then
    try
      let info ← (System.FilePath.mk path).metadata
      unless info.type == .file do throw (IO.userError "expected a regular reference file")
      reference := some info.byteSize.toNat
    catch e =>
      reportFileError prog path e
      return exitFail
  let size := request.size.resolve request.ioBlocks reference
  let mut status := exitOk
  for file in request.files do
    try resizeFile file size request.noCreate
    catch e =>
      reportFileError prog file e
      status := exitFail
  return status

/-- Standalone entry point for `truncate`. -/
abbrev TruncateApplet := AppletTag "truncate" runTruncate

end Lutils
