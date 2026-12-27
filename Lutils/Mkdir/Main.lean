-- SPDX-License-Identifier: Apache-2.0
/- Mkdir utility implementation. -/
import Batteries.Data.Except
import Lutils.Shared.Cli
import Lutils.Shared.Link
import Lutils.Shared.Path

namespace Lutils

@[extern "lu_mkdir_mode"] private opaque mkdirMode (path : @& String)
    (mode : UInt32) (parents : Bool) : IO Unit

namespace Mkdir

private def octalDigit (c : Char) : Bool := c >= '0' && c <= '7'

private def appendDigit (bits : Nat) (c : Char) := bits * 8 + (c.toNat - '0'.toNat)

private def readDigits (bits : Nat) : List Char → Option Nat
  | [] => some bits
  | c :: rest =>
    if octalDigit c then
      let next := appendDigit bits c
      if next ≤ 0o777 then readDigits next rest else none
    else none

private theorem prefix_le_value (bits : Nat) (digits : List Char) :
    bits ≤ digits.foldl appendDigit bits := by
  induction digits generalizing bits with
  | nil => exact Nat.le_refl _
  | cons c cs ih =>
    have step : bits ≤ appendDigit bits c := by unfold appendDigit; omega
    exact Nat.le_trans step (ih _)

/-- Rejecting an oversized prefix never discards an octal mode that would fit. -/
private theorem readDigits_iff (bits value : Nat) (digits : List Char) (bound : bits ≤ 0o777) :
    readDigits bits digits = some value ↔
      digits.all octalDigit = true ∧ digits.foldl appendDigit bits = value ∧ value ≤ 0o777 := by
  induction digits generalizing bits with
  | nil => simp [readDigits]; omega
  | cons c cs ih =>
    simp only [readDigits, List.all_cons, Bool.and_eq_true, List.foldl_cons]
    split
    next valid =>
      split
      next fits =>
        rw [ih _ fits]
        simp [valid]
      next overflow =>
        constructor
        · intro impossible; contradiction
        · rintro ⟨_, rfl, le⟩
          exact (overflow (Nat.le_trans (prefix_le_value _ cs) le)).elim
    next invalid => simp [invalid]

private structure Options where
  parents : Bool
  mode : Option UInt32
  operands : List String
  deriving DecidableEq

private inductive ParseError where
  | option (message : String)
  | invalidMode (raw : String)
  | missingOperand
  deriving DecidableEq

open scoped TextApplet in
private def parse (args : List String) : Except ParseError Options := do
  let opts ← match cli% args ["-p", "--parents", "-v", "--verbose",
      "-m" : required, "--mode" : required] with
    | .ok opts => pure opts
    | .error msg => throw (.option msg)
  -- The parser stores options newest first, including across the two spellings.
  let mode ← opts.options.head?.mapM fun (_, raw) => do
    if raw.isEmpty then throw (.invalidMode raw)
    let some bits := readDigits 0 raw.toList | throw (.invalidMode raw)
    return bits.toUInt32
  if opts.operands.isEmpty then throw .missingOperand
  return ⟨opts.has "-p" || opts.has "--parents", mode, opts.operands⟩

#guard parse ["first", "-m888", "--mode=00777", "-p", "--", "-v"] =
  .ok ⟨true, some 0o777, ["first", "-v"]⟩
#guard parse ["--parents", "-v", "dir///"] = .ok ⟨true, none, ["dir///"]⟩
#guard parse ["-m", "0", "d"] = .ok ⟨false, some 0, ["d"]⟩
#guard parse ["-m700", "--mode=1000"] = .error (.invalidMode "1000")
#guard parse ["--mode=", "dir"] = .error (.invalidMode "")
#guard parse ["-m78", "dir"] = .error (.invalidMode "78")
#guard parse ["-m888", "--mode"] = .error (.option "missing value for --mode")
#guard parse ["-p"] = .error .missingOperand

private def mkdirFailure (operand : String) (parents : Bool) (e : IO.Error) :
    IO (String × String) := do
  match e with
  | .alreadyExists (some path) _ _ =>
    -- createDirAll reports the component where it stopped. GNU diagnoses
    -- traversal of a non-directory parent, but keeps EEXIST for dangling links.
    if parents && path != stripTrailingSlashes operand then
      if ← (System.FilePath.mk path).pathExists then
        return (path, "Not a directory")
      return (path, describeError e)
  | .inappropriateType _ _ _ => return (operand, "Not a directory")
  | _ => pure ()
  return (operand, describeError e)

private def create (prog : String) (opts : Options) : IO UInt32 := do
  let mut status := exitOk
  for d in opts.operands do
    try
      if let some bits := opts.mode then
        if opts.parents then
          -- Only the leaf gets the explicit mode, even with trailing slashes.
          let path : System.FilePath := stripTrailingSlashes d
          if let some parent := path.parent then IO.FS.createDirAll parent
        mkdirMode d bits opts.parents
      else if opts.parents then IO.FS.createDirAll d
      else IO.FS.createDir d
    catch e =>
      let (path, reason) ← mkdirFailure d opts.parents e
      reportError prog s!"cannot create directory {← linkQuote path}: {reason}"
      status := exitFail
  return status

end Mkdir

/-- `mkdir [-p] [-m OCTAL] DIRECTORY...` -/
def runMkdir : Applet := fun prog args => do
  let usage := "mkdir [-p] [-m OCTAL] DIRECTORY..."
  if let some code ← handleMetaFlags prog usage args then return code
  match Mkdir.parse args with
  | .ok opts => Mkdir.create prog opts
  | .error err =>
    match err with
    | .option message => reportError prog message
    | .invalidMode raw => reportError prog s!"invalid mode {← linkQuote raw}"
    | .missingOperand =>
      reportError prog "missing operand"
      IO.eprintln s!"Usage: {usage}"
    return exitFail

/-- Standalone entry point for `mkdir`. -/
abbrev MkdirApplet := AppletTag "mkdir" runMkdir

end Lutils
