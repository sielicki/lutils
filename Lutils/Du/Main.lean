-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.FileStat
import Lutils.Shared.Glob
import Lutils.Shared.HeadTail
import Lutils.Shared.RoundUp
import Std.Data.HashSet

namespace Lutils
namespace Du

open ByteUnits

inductive Mode where
  | allocated
  | apparent
  | bytes
  deriving BEq

inductive Scale where
  | blocks (size : Nat) (suffix : String)
  | human (decimal : Bool)

structure Options where
  mode : Mode := .allocated
  scale : Option Scale := none
  summarize : Bool := false
  all : Bool := false
  total : Bool := false
  separate : Bool := false
  countLinks : Bool := false
  oneFS : Bool := false
  followRoots : Bool := false
  zero : Bool := false
  maxDepth : Option Nat := none
  exclude : List Glob.Pattern := []

private def blockSize (raw : String) : Except String Scale := do
  let invalid := s!"invalid --block-size argument '{raw}'"
  let (digits, suffix) := raw.toList.span Char.isDigit
  let suffix := String.ofList suffix
  let some unit := sizeSuffixMultiplier suffix | throw invalid
  if digits.isEmpty && !suffix.isEmpty then return .blocks unit suffix
  let some n := (String.ofList digits).toNat? | throw invalid
  if n == 0 then throw invalid
  return .blocks (n * unit) ""

private def withValue (o : Options) (key value : String) : Except String Options := do
  match key with
  | "-d" | "--max-depth" =>
    let some depth := value.toNat? | throw s!"invalid maximum depth '{value}'"
    return { o with maxDepth := some depth }
  | "--exclude" => return { o with exclude := Glob.compile value :: o.exclude }
  | _ => return { o with scale := some (← blockSize value) }

/-- In a cluster such as `-abd1`, the argument to d consumes the rest. -/
private def shortFlags : List Char → List String
  | [] => []
  | c :: rest =>
    let key := "-" ++ String.singleton c
    if c == 'd' || c == 'B' then
      if rest.isEmpty then [key] else [key, String.ofList rest]
    else key :: shortFlags rest

private def flags (arg : String) : List String :=
  if !arg.startsWith "--" then shortFlags arg.toList.tail
  else if let some key := ["--exclude", "--max-depth", "--block-size"].find?
      (fun k => arg.startsWith (k ++ "=")) then
    [key, (arg.drop (key.length + 1)).copy]
  else [arg]

def parseArgs (args : List String) : Except String (Options × List String) := do
  let mut o : Options := {}
  let mut roots := []
  let mut pending : Option String := none
  let mut literal := false
  for arg in args do
    if pending.isNone then
      if literal || !arg.startsWith "-" || arg == "-" then
        roots := arg :: roots
        continue
      if arg == "--" then
        literal := true
        continue
    for word in (if pending.isSome then [arg] else flags arg) do
      if let some key := pending then
        o ← withValue o key word
        pending := none
        continue
      match word with
      | "-d" | "--max-depth" | "-B" | "--block-size" | "--exclude" => pending := some word
      | "-b" | "--bytes" => o := { o with mode := .bytes, scale := none }
      | "-A" | "--apparent-size" =>
        if o.mode != .bytes then o := { o with mode := .apparent }
      | "-s" | "--summarize" => o := { o with summarize := true }
      | "-a" | "--all" => o := { o with all := true }
      | "-c" | "--total" => o := { o with total := true }
      | "-S" | "--separate-dirs" => o := { o with separate := true }
      | "-l" | "--count-links" => o := { o with countLinks := true }
      | "-x" | "--one-file-system" => o := { o with oneFS := true }
      | "-D" | "-H" | "--dereference-args" => o := { o with followRoots := true }
      | "-P" | "--no-dereference" => o := { o with followRoots := false }
      | "-0" | "--null" => o := { o with zero := true }
      | "-k" => o := { o with scale := some (.blocks bytesPerKiB "") }
      | "-m" => o := { o with scale := some (.blocks bytesPerMiB "") }
      | "-h" | "--human-readable" => o := { o with scale := some (.human false) }
      | "--si" => o := { o with scale := some (.human true) }
      | _ => throw s!"unsupported option '{word}'"
  if let some key := pending then throw s!"missing value for {key}"
  if o.summarize && o.all then throw "cannot both summarize and show all entries"
  if o.summarize && o.maxDepth.any (· != 0) then
    throw "summarizing conflicts with nonzero --max-depth"
  return (o, if roots.isEmpty then ["."] else roots.reverse)

/-- Only regular files and symlink contents contribute to apparent size. -/
def apparentBytes (kind : Char) (size : Nat) : Nat :=
  if kind == '-' || kind == 'l' then size else 0

/-- Allocated totals count st_blocks. The other modes already count bytes. -/
private def Mode.totalBytes (mode : Mode) (total : Nat) : Nat :=
  if mode == .allocated then total * FileStat.bytesPerBlock else total

/-- Round only after summing. -/
def Mode.display (mode : Mode) (total : Nat) : Nat :=
  if mode == .bytes then total else ceilDiv (mode.totalBytes total) bytesPerKiB

/-- The displayed count is the least number of output units covering the total. -/
theorem Mode.display_le_iff (mode : Mode) (total limit : Nat) :
    mode.display total ≤ limit ↔
      match mode with
      | .allocated => total * 512 ≤ limit * 1024
      | .apparent => total ≤ limit * 1024
      | .bytes => total ≤ limit := by
  have bounds (n : Nat) : ceilDiv n bytesPerKiB ≤ limit ↔ n ≤ limit * bytesPerKiB :=
    Nat.lt_succ_iff.symm.trans (ceilDiv_lt_succ_iff n limit (d := bytesPerKiB) (by decide))
  cases mode with
  | allocated => exact bounds (total * FileStat.bytesPerBlock)
  | apparent => exact bounds total
  | bytes => exact Iff.rfl

-- Show a decimal place only when rounding up to tenths gives less than 10.0.
private def humanTenthsLimit : Nat := 100

/-- Promote to the next suffix when rounding up to whole units reaches the base.
Keep the largest suffix even if the count overflows that range. -/
private def humanUnit? (bytes base unit : Nat) (suffix : String) : Option String := do
  let whole := ceilDiv bytes unit
  guard (whole < base || suffix == "Q")
  let tenths := ceilDiv (10 * bytes) unit
  if tenths < humanTenthsLimit then return s!"{tenths / 10}.{tenths % 10}{suffix}"
  return toString whole ++ suffix

private def humanSize (bytes : Nat) (decimal : Bool) : String := Id.run do
  let base := if decimal then decimalStep else binaryStep
  if bytes < base then return toString bytes
  let mut unit := 1
  for suffix in [if decimal then "k" else "K", "M", "G", "T", "P", "E", "Z", "Y", "R", "Q"] do
    unit := unit * base
    if let some size := humanUnit? bytes base unit suffix then return size
  return toString bytes

def Options.row (o : Options) (path : String) (n : Nat) : String :=
  let bytes := o.mode.totalBytes n
  let size := match o.scale with
    | none => toString (o.mode.display n)
    | some (.blocks unit suffix) => toString (ceilDiv bytes unit) ++ suffix
    | some (.human decimal) => humanSize bytes decimal
  size ++ "\t" ++ path ++ (if o.zero then "\x00" else "\n")

def Options.visible (o : Options) (depth : Nat) (dir : Bool) : Bool :=
  depth == 0 || (!o.summarize && (dir || o.all) && !o.maxDepth.any (· < depth))

private def Options.excluded (o : Options) (path : String) : Bool := Id.run do
  if o.exclude.isEmpty then return false
  let name := path.toUTF8
  if o.exclude.any (·.matches name) then return true
  -- Unanchored patterns can start after any slash in the operand.
  for h : i in [:name.size] do
    if name[i] == '/'.toNat.toUInt8 && o.exclude.any (·.matches (name.extract (i + 1) name.size)) then
      return true
  return false

abbrev Seen := Std.HashSet (Nat × Nat)

def record (seen : Seen) (track : Bool) (id : Nat × Nat) : Bool × Seen :=
  if !track then (true, seen)
  else if seen.contains id then (false, seen)
  else (true, seen.insert id)

/-- A second visit to the same device and inode contributes no row or size. -/
theorem record_duplicate (seen : Seen) (id : Nat × Nat) :
    record (seen.insert id) true id = (false, seen.insert id) := by
  simp [record]

private def selection (args : List String) :=
  (parseArgs args).toOption.map fun (o, files) => (o.mode, files)

#guard selection ["-s"] == some (.allocated, ["."])
#guard selection ["--apparent-size", "tree"] == some (.apparent, ["tree"])
#guard selection ["first", "-sb", "--apparent-size", "--", "-b"] == some (.bytes, ["first", "-b"])
#guard selection ["--apparent-size", "--bytes"] == some (.bytes, ["."])
#guard (parseArgs ["--unknown"]).toOption.isNone
#guard (parseArgs ["-xbls"]).toOption.any fun (o, _) =>
  o.oneFS && o.countLinks && o.visible 0 true && !o.visible 1 true
#guard (parseArgs ["-abd1"]).toOption.any fun (o, _) => o.visible 1 false && !o.visible 2 true
#guard (parseArgs ["-s", "-a"]).toOption.isNone
#guard [0, 1, 2, 3].map Mode.allocated.display == [0, 1, 1, 2]
#guard [0, 1023, 1024, 1025].map Mode.apparent.display == [0, 1, 1, 2]
#guard Mode.apparent.display (apparentBytes '-' 511 + apparentBytes 'l' 513) == 1
#guard Mode.bytes.display (apparentBytes 'd' 4096 + apparentBytes '-' 7) == 7
#guard humanSize 4096 false == "4.0K"
#guard humanSize 10241 false == "11K"
#guard humanSize 1000 true == "1.0k"
#guard [9900, 9901].map (humanSize · true) == ["9.9k", "10k"]
#guard [999000, 999001].map (humanSize · true) == ["999k", "1.0M"]
#guard (parseArgs ["-m"]).toOption.any fun (o, _) => o.row "x" 2049 == "2\tx\n"
#guard (record (({} : Seen).insert (1, 2)) true (2, 2)).1
#guard (record (({} : Seen).insert (1, 2)) false (1, 2)).1

private structure Accounting where
  seen : Seen := {}
  total : Nat := 0
  status : UInt32 := exitOk
  deriving Inhabited

/-- Only identity, grand total and exit status cross subtree boundaries.
Each call returns the unrounded amount to add to its immediate parent. -/
private partial def visit (prog : String) (o : Options) (multiple : Bool)
    (path : System.FilePath) (depth parentDevice : Nat) (acc : Accounting) :
    IO (Nat × Accounting) := do
  let name := path.toString
  if o.excluded name then return (0, acc)
  let st ← match ← (FileStat.read name (depth == 0 && o.followRoots)).toBaseIO with
    | .ok st => pure st
    | .error e =>
      reportError prog s!"cannot access '{name}': {describeError e}"
      return (0, { acc with status := exitFail })
  if o.oneFS && depth != 0 && st.device != parentDevice then return (0, acc)
  let kind := FileStat.kind st.mode
  let dir := kind == 'd'
  let track := !o.countLinks && (multiple || (!dir && st.links > 1))
  let ⟨seen, total, status⟩ := acc
  let (count, seen) := record seen track (st.device, st.inode)
  if !count then return (0, ⟨seen, total, status⟩)
  let own := if o.mode == .allocated then st.blocks else apparentBytes kind st.size.toNat
  let mut state : Accounting := ⟨seen, total + own, status⟩
  let mut subtotal := own
  if dir then
    match ← path.readDir.toBaseIO with
    | .error e =>
      reportError prog s!"cannot read directory '{name}': {describeError e}"
      state := { state with status := exitFail }
    | .ok entries =>
      for entry in entries do
        let child := if name.endsWith "/" then name ++ entry.fileName else entry.path.toString
        let (amount, after) ← visit prog o multiple child (depth + 1) st.device state
        subtotal := subtotal + amount
        state := after
  if o.visible depth dir then writeStdout (o.row name subtotal).toUTF8
  return (if dir && o.separate then 0 else subtotal, state)

end Du

open Du in
def runDu : Applet := fun prog args => do
  let usage := "du [-0abcDhklsSmx] [-B SIZE] [-d DEPTH] [--exclude=PATTERN] [FILE]..."
  if let some code ← handleMetaFlags prog usage args then return code
  let (o, files) ← match parseArgs args with
    | .ok parsed => pure parsed
    | .error msg =>
      reportError prog msg
      return exitFail
  let mut state : Accounting := {}
  let multiple := !files.tail.isEmpty
  for root in files do
    let (_, after) ← visit prog o multiple root 0 0 state
    state := after
  if o.total then writeStdout (o.row "total" state.total).toUTF8
  return state.status

/-- Standalone entry point for `du`. -/
abbrev DuApplet := AppletTag "du" runDu

end Lutils
