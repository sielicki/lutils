-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.Common

namespace Lutils

@[extern "lu_truncate"] private opaque resizeFile (path : @& String)
    (size : UInt64) (noCreate : Bool) : IO Unit

namespace Truncate

structure Request where
  size : UInt64
  noCreate : Bool
  files : List String
  deriving DecidableEq

def parseSize (raw : String) : Except String UInt64 :=
  match raw.toNat? with
  | none => .error "expected an absolute byte count"
  | some n =>
    if n < 2 ^ 63 then .ok (UInt64.ofNat n)
    else .error "byte count out of range"

/-- The native argument preserves the absolute byte count exactly and fits a signed offset. -/
theorem parseSize_iff (raw : String) (size : UInt64) :
    parseSize raw = .ok size ↔ raw.toNat? = some size.toNat ∧ size.toNat < 2 ^ 63 := by
  cases h : raw.toNat? with
  | none => simp [parseSize, h]
  | some n =>
    by_cases fits : n < 2 ^ 63
    · have exactSize : (UInt64.ofNat n).toNat = n :=
        Nat.mod_eq_of_lt (Nat.lt_trans fits (show 2 ^ 63 < 2 ^ 64 by decide))
      simp only [parseSize, h, ite_eq_left fits, Except.ok.injEq, ← UInt64.toNat_inj,
        exactSize, Option.some.injEq]
      omega
    · simp [parseSize, h, fits]
      omega

def parseArgs (args : List String) : Except String Request := do
  let isNoCreate := fun (arg : String) => arg == "-c" || arg == "--no-create"
  let (flags, rest) := args.span isNoCreate
  let "-s" :: raw :: operands := rest | throw "expected -s SIZE FILE..."
  let size ← parseSize raw
  let (moreFlags, files) := operands.partition isNoCreate
  let noCreate := !flags.isEmpty || !moreFlags.isEmpty
  if files.isEmpty || files.any (·.startsWith "-") then throw "expected file operands"
  return { size, noCreate, files }

#guard parseArgs ["-s", "0", "file"] = .ok ⟨0, false, ["file"]⟩
#guard parseArgs ["-c", "-s", "2", "missing"] = .ok ⟨2, true, ["missing"]⟩
#guard parseArgs ["-s", "04", "a", "--no-create", "b"] = .ok ⟨4, true, ["a", "b"]⟩
#guard parseArgs ["-s", "1", "-c"] = .error "expected file operands"
#guard parseArgs ["-s", "1", "a", "-x"] = .error "expected file operands"
#guard parseArgs ["-s", "-1"] = .error "expected an absolute byte count"
#guard parseSize "9223372036854775807" = .ok 9223372036854775807
#guard parseSize "9223372036854775808" = .error "byte count out of range"
#guard parseSize "18446744073709551617" = .error "byte count out of range"

end Truncate

/-- `truncate [-c|--no-create] -s SIZE FILE...` sets an absolute byte count.
The no-create option skips missing files and still resizes existing single-link regular files. -/
def runTruncate : Applet := fun prog args => do
  let usage := "truncate [-c|--no-create] -s SIZE FILE..."
  if let some code ← handleMetaFlags prog usage args then return code
  let request ← match Truncate.parseArgs args with
    | .ok request => pure request
    | .error msg =>
        reportError prog msg
        return exitFail
  let mut status := exitOk
  for file in request.files do
    try resizeFile file request.size request.noCreate
    catch e =>
      reportFileError prog file e
      status := exitFail
  return status

/-- Standalone entry point for `truncate`. -/
abbrev TruncateApplet := AppletTag "truncate" runTruncate

end Lutils
