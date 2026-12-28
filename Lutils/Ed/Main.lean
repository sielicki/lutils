-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet

namespace Lutils
namespace Ed

open scoped TextApplet in
def options (args : List String) : Except String (Bool × Option String) := do
  let opts ← cli% args ["-s"]
  if opts.operands.length > 1 then throw "too many files"
  return (opts.has "-s", opts.operands.head?)

/-- Keep the original line terminators, including an incomplete final line. -/
def splitLines (bytes : ByteArray) : Array ByteArray := Id.run do
  let mut lines := #[]
  let mut start := 0
  for h : i in [:bytes.size] do
    if bytes[i] == Ascii.Control.lf.byte then
      lines := lines.push (bytes.extract start (i + 1))
      start := i + 1
  if start < bytes.size then lines := lines.push (bytes.extract start bytes.size)
  return lines

private def address (raw : String) (current total fallback : Nat) : Except String Nat :=
  match raw.trimAscii.copy with
  | "" => .ok fallback
  | "." => .ok current
  | "$" => .ok total
  | n => TextApplet.parseNatural n

private def range (raw : String) (current total : Nat) : Except String (Nat × Nat) := do
  match raw.splitOn "," with
  | [addr] =>
    let n ← address addr current total current
    return (n, n)
  | [a, b] =>
    return (← address a current total 1, ← address b current total total)
  | _ => throw "invalid address range"

structure Edit where
  before : Nat
  after : Nat
  first : Nat
  needsInput : Bool
  deriving DecidableEq

inductive Command where
  | quit
  | number (line : Nat)
  | print (first last : Nat)
  | edit (op : Edit)
  deriving DecidableEq

/-- Convert a one-based line address to a buffer index. Inserting into an
empty buffer also uses index zero, even though the current address is zero. -/
private def lineIndex (addr : Nat) : Nat := addr - 1

/-- Resolve addresses before reading any replacement text. Edits use zero-based
half-open intervals, so append and insert replace an empty interval. -/
def parse (line : String) (current total : Nat) : Except String Command := do
  let text := line.trimAscii.copy
  if text == "q" then return .quit
  let (addr, action) := text.toList.span (fun c =>
    c.isDigit || c == ',' || c == '$' || c == '.' || isAsciiSpace c)
  let verb := String.ofList action
  let (first, stop) ← range (String.ofList addr) current total
  if first > stop || stop > total then throw "invalid address range"
  if verb == "=" then return .number first
  if verb == "p" || verb.isEmpty then
    let start := if verb.isEmpty then (if addr.isEmpty then current + 1 else stop) else first
    let finish := if verb.isEmpty then start else stop
    if start == 0 || finish > total then throw "invalid print range"
    return .print start finish
  unless ["a", "i", "c", "d"].contains verb do throw "unsupported command"
  let emptyInsert := verb == "i" && addr.isEmpty && total == 0
  if first == 0 && verb != "a" && !emptyInsert then throw "invalid address"
  if first != stop && (verb == "a" || verb == "i") then throw "expected one address"
  let before := if verb == "a" then first else lineIndex first
  let after := if verb == "d" || verb == "c" then stop else before
  return .edit { before, after, first, needsInput := verb != "d" }

structure Buffer where
  lines : Array ByteArray
  current : Nat

def replace (lines : Array ByteArray) (op : Edit) (added : Array ByteArray) : Buffer :=
  let result := lines.extract 0 op.before ++ added ++ lines.extract op.after lines.size
  -- Empty append and insert keep the addressed line. After deletion, that
  -- address selects the following line or falls back to the new last line.
  let current := if added.size = 0 then min op.first result.size else op.before + added.size
  ⟨result, current⟩

/-- An edit accounts for every line and keeps the cursor in bounds. An empty
append at address zero can leave the cursor before a nonempty buffer. -/
theorem replace_spec (lines added : Array ByteArray) (op : Edit)
    (ordered : op.before ≤ op.after) (bound : op.after ≤ lines.size) :
    let result := replace lines op added
    result.lines.size = lines.size - (op.after - op.before) + added.size ∧
    result.current ≤ result.lines.size ∧
    (result.current = 0 ↔ result.lines.size = 0 ∨ (added.size = 0 ∧ op.first = 0)) := by
  simp only [replace, Array.size_append, Array.size_extract]
  split <;> omega

#guard options ["-s", "one", "two"] = .error "too many files"
#guard splitLines (ByteArray.mk #[255, 10, 0]) == #[ByteArray.mk #[255, 10], ByteArray.mk #[0]]
#guard parse "i" 0 0 = .ok (.edit ⟨0, 0, 0, true⟩)
#guard parse "0a" 1 2 = .ok (.edit ⟨0, 0, 0, true⟩)
#guard parse ".,$c" 2 4 = .ok (.edit ⟨1, 4, 2, true⟩)
#guard parse ",d" 2 4 = .ok (.edit ⟨0, 4, 1, false⟩)
#guard match parse "a" 1 2 with
  | .ok (.edit op) => (replace (splitLines "a\nb\n".toUTF8) op #[]).current == 1
  | _ => false
#guard parse "" 1 2 = .ok (.print 2 2)
#guard parse "1,2i" 2 2 = .error "expected one address"
#guard parse "1,$w out" 1 2 = .error "unsupported command"

end Ed

private def edInput (input : IO.FS.Stream) : IO (Array ByteArray) := do
  let mut added := #[]
  let mut line := ByteArray.empty
  repeat
    let some byte := (← input.read 1)[0]? | throw (IO.userError "unterminated input")
    line := line.push byte
    if byte == Ascii.Control.lf.byte then
      if line == ".\n".toUTF8 then break
      added := added.push line
      line := ByteArray.empty
  return added

/-- Noninteractive editing is confined to the buffer. Print writes selected
lines to stdout and no command overwrites the input file. -/
def runEd : Applet := TextApplet.run "ed [-s] [FILE]" fun args => do
  let (silent, file) ← IO.ofExcept (Ed.options args)
  let mut lines : Array ByteArray := #[]
  if let some path := file then
    let bytes ← IO.FS.readBinFile path
    lines := Ed.splitLines bytes
    if !silent then IO.println bytes.size
  let mut buffer : Ed.Buffer := ⟨lines, lines.size⟩
  let input ← IO.getStdin
  let stdout ← IO.getStdout
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    match ← IO.ofExcept (Ed.parse line buffer.current buffer.lines.size) with
    | .quit => break
    | .number n => IO.println n
    | .print first last =>
      for row in buffer.lines.toSubarray (Ed.lineIndex first) last do stdout.write row
      buffer := { buffer with current := last }
    | .edit op =>
      let added ← if op.needsInput then edInput input else pure #[]
      buffer := Ed.replace buffer.lines op added
    stdout.flush
  return exitOk

abbrev EdApplet := AppletTag "ed" runEd

end Lutils
