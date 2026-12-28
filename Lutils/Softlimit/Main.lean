-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

@[extern "lu_softlimit_exec"] private opaque execLimited
    (args : @& Array String) (core fileSize openFiles cpu : @& Option UInt32) : IO Unit

private structure SoftLimits where
  core : Option UInt32 := none
  fileSize : Option UInt32 := none
  openFiles : Option UInt32 := none
  cpu : Option UInt32 := none
  deriving DecidableEq

private structure SoftlimitCommand where
  program : String
  args : List String
  limits : SoftLimits
  deriving DecidableEq

-- The command accepts nonnegative signed limits even though the native
-- interface carries the checked value in a UInt32.
private def maxSoftLimit : Nat := Int32.maxValue.toInt.toNat

def parseSoftlimitValue (raw : String) : Except String UInt32 :=
  match raw.toNat? with
  | none => .error s!"invalid limit: {raw}"
  | some n =>
    if n ≤ maxSoftLimit then .ok n.toUInt32
    else .error s!"limit out of range: {raw}"

/-- The native cap equals the requested decimal value, including zero, without wraparound. -/
theorem parseSoftlimitValue_iff (raw : String) (cap : UInt32) :
    parseSoftlimitValue raw = .ok cap ↔ raw.toNat? = some cap.toNat ∧ cap.toNat ≤ 2147483647 := by
  unfold parseSoftlimitValue
  cases raw.toNat? with
  | none => simp
  | some n =>
    simp only [show maxSoftLimit = 2147483647 by rfl]
    by_cases h : n ≤ 2147483647
    · have fits : n.toUInt32.toNat = n := Nat.mod_eq_of_lt (show n < 2 ^ 32 by omega)
      simp only [ite_eq_left h, Except.ok.injEq, ← UInt32.toNat_inj, fits, Option.some.injEq]
      omega
    · simp [h]
      omega

private def limitUpdate? (limits : SoftLimits) : String → Option (UInt32 → SoftLimits)
  | "-c" => some fun n => { limits with core := some n }
  | "-f" => some fun n => { limits with fileSize := some n }
  | "-o" => some fun n => { limits with openFiles := some n }
  | "-t" => some fun n => { limits with cpu := some n }
  | _ => none

/-- Consume only the wrapper options. The command owns the entire remaining argument list. -/
private def parseSoftlimit (args : List String) (limits : SoftLimits := {}) :
    Except String SoftlimitCommand := do
  match args with
  | [] | ["--"] => throw "missing command"
  | "--" :: program :: tail => return { program, args := tail, limits }
  | flag :: tail =>
    if !flag.startsWith "-" then return ⟨flag, tail, limits⟩
    let key := (flag.take 2).copy
    let some update := limitUpdate? limits key | throw s!"unsupported option: {flag}"
    let suffix := flag.drop key.length
    unless suffix.isEmpty do
      return ← parseSoftlimit tail (update (← parseSoftlimitValue suffix.copy))
    let raw :: rest := tail | throw s!"missing limit for {key}"
    parseSoftlimit rest (update (← parseSoftlimitValue raw))

#guard parseSoftlimit ["-o32", "-c0", "-o", "64", "--", "-cmd", "-t", "bad"] =
  .ok ⟨"-cmd", ["-t", "bad"], { core := some 0, openFiles := some 64 }⟩
#guard parseSoftlimit ["-f", "2147483647", "-t30", "cmd", "-o2"] =
  .ok ⟨"cmd", ["-o2"], { fileSize := some 2147483647, cpu := some 30 }⟩
#guard parseSoftlimitValue "2147483648" = .error "limit out of range: 2147483648"
#guard parseSoftlimit ["-o4294967296", "cmd"] = .error "limit out of range: 4294967296"
#guard parseSoftlimit ["-f", "-1", "cmd"] = .error "invalid limit: -1"
#guard parseSoftlimit ["-t"] = .error "missing limit for -t"
#guard parseSoftlimit ["-c0", "--"] = .error "missing command"
#guard parseSoftlimit ["-z"] = .error "unsupported option: -z"

def runSoftlimit : Applet := Posix.command
    "softlimit [-c BYTES] [-f BYTES] [-o FILES] [-t SECONDS] [--] COMMAND [ARG]..." fun args => do
  let command ← IO.ofExcept (parseSoftlimit args)
  let limits := command.limits
  execLimited (command.program :: command.args).toArray
    limits.core limits.fileSize limits.openFiles limits.cpu

abbrev SoftlimitApplet := AppletTag "softlimit" runSoftlimit

end Lutils
