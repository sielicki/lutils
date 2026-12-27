-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteFold
import Lutils.Shared.Common
import Lutils.Shared.TextArgs

namespace Lutils.Strings

structure Options where
  minimum : Nat := 4
  base : Nat := 0
  showFile : Bool := false
  operands : List String := []

def parseOptions (args : List String) : Except String Options := do
  let opts ← TextApplet.parseArgs args ["-a", "-f", "-o"] ["-n", "-t"]
  let minimum ← TextApplet.parseNatural (opts.get "-n" "4")
  if minimum == 0 || minimum > 2147483647 then throw "length out of range"
  let base ← match opts.get "-t" (if opts.has "-o" then "o" else "") with
    | "o" => pure 8
    | "x" => pure 16
    | "d" => pure 10
    | "" => pure 0
    | _ => throw "invalid offset base"
  return { minimum, base, showFile := opts.has "-f", operands := opts.operands }

structure State where
  offset : Nat := 0
  length : Nat := 0
  pending : ByteArray := ByteArray.empty

/-- Keep the entire run until it qualifies. Once printed, no bytes remain pending. -/
def Valid (minimum : Nat) (s : State) : Prop :=
  s.length ≤ s.offset ∧ s.pending.size = if s.length < minimum then s.length else 0

theorem initial_valid (minimum : Nat) : Valid minimum {} := by
  simp [Valid]

private def header (base start : Nat) (out label : ByteArray) : ByteArray :=
  let out := out ++ label
  if base == 0 then out
  else
    let pos := String.ofList (Nat.toDigits base start)
    (out ++ (padLeft 7 ' ' pos.toLower).toUTF8).push 32

@[inline] private def emit (opts : Options) (label : ByteArray) (acc : State × ByteArray)
    (byte : UInt8) : State × ByteArray :=
  let s := acc.1
  let next := s.offset + 1
  if (32 ≤ byte && byte < 127) || byte == 9 then
    let count := s.length + 1
    if count < opts.minimum then
      (⟨next, count, s.pending.push byte⟩, acc.2)
    else
      let out := if count == opts.minimum then
          header opts.base (s.offset - s.length) acc.2 label ++ s.pending
        else acc.2
      (⟨next, count, ByteArray.empty⟩, out.push byte)
  else
    (⟨next, 0, ByteArray.empty⟩, if s.length ≥ opts.minimum then acc.2.push 10 else acc.2)

private theorem emit_valid (opts : Options) (label : ByteArray) (acc : State × ByteArray)
    (byte : UInt8) (ok : Valid opts.minimum acc.1) :
    (emit opts label acc byte).1.offset = acc.1.offset + 1 ∧
      Valid opts.minimum (emit opts label acc byte).1 := by
  obtain ⟨bound, pending⟩ := ok
  simp only [emit]
  split
  · split
    next small =>
      have prev : acc.1.length < opts.minimum := by omega
      simp [Valid, small, pending, prev, bound]
    next large => simp [Valid, large, bound]
  · simp [Valid]

def step (opts : Options) (label : ByteArray) (s : State) (input : ByteArray) :
    State × ByteArray :=
  foldBytes (emit opts label) (s, ByteArray.empty) input

/-- Offsets count every byte, including skipped bytes and run terminators. -/
theorem step_valid (opts : Options) (label : ByteArray) (s : State) (input : ByteArray)
    (ok : Valid opts.minimum s) :
    (step opts label s input).1.offset = s.offset + input.size ∧
      Valid opts.minimum (step opts label s input).1 := by
  have aux (bytes : List UInt8) (acc : State × ByteArray) (valid : Valid opts.minimum acc.1) :
      (bytes.foldl (emit opts label) acc).1.offset = acc.1.offset + bytes.length ∧
        Valid opts.minimum (bytes.foldl (emit opts label) acc).1 := by
    induction bytes generalizing acc with
    | nil => exact ⟨rfl, valid⟩
    | cons b bs ih =>
      obtain ⟨offset, post⟩ := emit_valid opts label acc b valid
      obtain ⟨offset', post'⟩ := ih _ post
      refine ⟨?_, post'⟩
      rw [List.foldl_cons, List.length_cons, offset', offset]
      omega
  rw [step, foldBytes_eq_foldl]
  simpa using aux input.data.toList (s, ByteArray.empty) ok

/-- A run of any length needs at most minimum - 1 bytes between reads. -/
theorem pending_lt (opts : Options) (label : ByteArray) (s : State) (input : ByteArray)
    (ok : Valid opts.minimum s) (positive : 0 < opts.minimum) :
    (step opts label s input).1.pending.size < opts.minimum := by
  rw [(step_valid opts label s input ok).2.2]
  split <;> assumption

def transducer (opts : Options) (path : String) : ByteStreamTransducer State Unit :=
  let name := if opts.operands.isEmpty then "{standard input}" else path
  let label := if opts.showFile then (name ++ ": ").toUTF8 else ByteArray.empty
  { initial := {}
    step := step opts label
    finish := fun s => (if s.length ≥ opts.minimum then "\n".toUTF8 else ByteArray.empty, ()) }

#guard (parseOptions ["-n0"]).toOption.isNone
#guard (parseOptions ["-n2147483648"]).toOption.isNone
#guard (parseOptions ["-t", "z"]).toOption.isNone
#guard ((parseOptions ["-o", "-tx", "-n1"]).toOption.map (fun o => (o.minimum, o.base))) ==
  some (1, 16)

#guard (let runs := transducer { minimum := 3, showFile := true, base := 10 } "-"
        let (s, a) := runs.step runs.initial (ByteArray.mk #[255, 65, 9])
        let (t, b) := runs.step s "BC".toUTF8
        a.isEmpty && b == "{standard input}:       1 A\tBC".toUTF8 &&
          (runs.finish t).1 == "\n".toUTF8)
#guard (step {} ByteArray.empty {} (ByteArray.mk #[97, 98, 0, 99, 100])).2.isEmpty

end Lutils.Strings
