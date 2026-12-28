-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet

namespace Lutils

namespace Fallocate

open ByteUnits

private def allocationBytes (s : String) : Except String Nat := do
  let (digits, suffix) := s.toList.span Char.isDigit
  let n ← TextApplet.parseNatural (String.ofList digits)
  let scale : Nat ← match String.ofList suffix with
    | "" => pure 1
    | "K" | "k" | "KiB" | "kiB" => pure bytesPerKiB
    | "M" | "m" | "MiB" | "miB" => pure bytesPerMiB
    | "G" | "g" | "GiB" | "giB" => pure bytesPerGiB
    | "KB" => pure bytesPerKB
    | "MB" => pure bytesPerMB
    | "GB" => pure bytesPerGB
    | _ => throw s!"invalid size: '{s}'"
  return n * scale

/-- The exclusive end of the allocation must fit in a signed 64-bit file offset. -/
structure Plan where
  path : String
  offset : Nat
  length : Nat
  valid : 0 < length ∧ offset + length < fileOffsetLimit

def checkedPlan (path : String) (offset length : Nat) : Except String Plan :=
  if h : 0 < length ∧ offset + length < fileOffsetLimit then .ok ⟨path, offset, length, h⟩
  else .error "invalid allocation range"

theorem checkedPlan_exact (path : String) (offset length : Nat) (p : Plan) :
    checkedPlan path offset length = .ok p ↔
      path = p.path ∧ offset = p.offset ∧ length = p.length := by
  constructor
  · intro h
    unfold checkedPlan at h
    split at h
    · cases h
      exact ⟨rfl, rfl, rfl⟩
    · contradiction
  · rintro ⟨rfl, rfl, rfl⟩
    rw [checkedPlan, dite_eq_left p.valid]

/-- Neither native argument wraps when converted from an unbounded byte count. -/
theorem Plan.native_exact (p : Plan) :
    p.offset.toUInt64.toNat = p.offset ∧ p.length.toUInt64.toNat = p.length := by
  have bounds := p.valid
  unfold fileOffsetLimit at bounds
  change p.offset % (2 ^ 64) = p.offset ∧ p.length % (2 ^ 64) = p.length
  constructor <;> apply Nat.mod_eq_of_lt <;> omega

open scoped TextApplet in
def parse (args : List String) : Except String Plan := do
  let opts ← cli% args ["-o" : required, "-l" : required]
  let [path] := opts.operands | throw "expected one file"
  let offset ← allocationBytes (opts.get "-o" "0")
  let length ← allocationBytes (opts.get "-l" "")
  checkedPlan path offset length

#guard (parse ["-o1KB", "-l", "1KiB", "--", "-out"]).toOption.any fun p =>
  p.path == "-out" && p.offset == 1000 && p.length == 1024
#guard (parse ["-o1MB", "-l1MiB", "out"]).toOption.any fun p =>
  p.offset == 1000000 && p.length == 1048576
#guard (parse ["-o1GB", "-l1GiB", "out"]).toOption.any fun p =>
  p.offset == 1000000000 && p.length == 1073741824
#guard (parse ["-l0", "-l4k", "out"]).toOption.any fun p => p.offset == 0 && p.length == 4096
#guard (parse ["-o9223372036854775806", "-l1", "out"]).toOption.isSome
#guard (parse ["-o9223372036854775807", "-l1", "out"]).toOption.isNone
#guard (parse ["-l18446744073709551617", "out"]).toOption.isNone
#guard (parse ["-l0", "out"]).toOption.isNone
#guard match parse ["-o1bad", "-l0", "out"] with
  | .error msg => msg == "invalid size: '1bad'"
  | _ => false
#guard match parse ["-o1bad", "out", "extra"] with
  | .error msg => msg == "expected one file"
  | _ => false

end Fallocate

@[extern "lu_fallocate"] private opaque allocateRange
    (path : @& String) (offset length : UInt64) : IO Unit

def runFallocate : Applet :=
  TextApplet.run "fallocate -l LENGTH [-o OFFSET] FILE" fun args => do
    let plan ← IO.ofExcept (Fallocate.parse args)
    try
      allocateRange plan.path plan.offset.toUInt64 plan.length.toUInt64
      return exitOk
    catch e =>
      reportError "fallocate" s!"fallocate '{plan.path}': {describeError e}"
      return exitFail

abbrev FallocateApplet := AppletTag "fallocate" runFallocate

end Lutils
