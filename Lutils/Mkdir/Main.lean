-- SPDX-License-Identifier: Apache-2.0
/- Mkdir utility implementation. -/
import Batteries.Data.Except
import Lutils.Shared.Cli
import Lutils.Shared.Filesystem
import Lutils.Shared.Link
import Lutils.Shared.Mode
import Lutils.Shared.Path
import Lutils.Shared.PathQuote

namespace Lutils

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
  verbose : Bool
  mode : Option UInt32
  operands : List String
  deriving DecidableEq

private inductive ParseError where
  | option (message : String)
  | invalidMode (raw : String)
  | missingOperand
  deriving DecidableEq

/-- Split clusters only up to the first value option. A separate mode and
everything after the option terminator must pass through unchanged. -/
private def expandFlags (args : List String) : List String := Id.run do
  let mut words := #[]
  let mut literal := false
  let mut value := false
  for arg in args do
    if literal || value then
      words := words.push arg
      value := false
    else if arg.startsWith "-p" || arg.startsWith "-v" then
      let (flags, rest) := arg.toList.tail.span (fun c => c == 'p' || c == 'v')
      if !rest.isEmpty && rest.head? != some 'm' then
        words := words.push arg
        continue
      for c in flags do words := words.push ("-" ++ String.singleton c)
      unless rest.isEmpty do
        words := words.push ("-" ++ String.ofList rest)
        value := rest == ['m']
    else
      words := words.push arg
      literal := arg == "--"
      value := arg == "-m" || arg == "--mode"
  return words.toList

private def permissions (raw : String) (mask : Nat) : Option UInt32 := do
  guard (!raw.isEmpty)
  let digits := raw.toList
  if digits.all Char.isDigit then return (← readDigits 0 digits).toUInt32
  -- mkdir cannot reliably control set-ID bits. Do not chmod a path that
  -- could have been replaced between creation and the mode change.
  guard (!raw.contains 's')
  -- Symbolic actions start at a=rwx. Only omitted classes consult the umask.
  let spec ← (Mode.parse raw).toOption
  return (spec.apply 0o777 mask true).toUInt32

open scoped TextApplet in
private def parse (args : List String) (mask : Nat := 0) : Except ParseError Options := do
  let opts ← match cli% (expandFlags args) ["-p", "--parents", "-v", "--verbose",
      "-m" : required, "--mode" : required] with
    | .ok opts => pure opts
    | .error msg => throw (.option msg)
  -- The parser stores options newest first, including across the two spellings.
  let mode ← opts.options.head?.mapM fun (_, raw) => do
    let some bits := permissions raw mask | throw (.invalidMode raw)
    return bits
  if opts.operands.isEmpty then throw .missingOperand
  let parents := opts.has "-p" || opts.has "--parents"
  let verbose := opts.has "-v" || opts.has "--verbose"
  return ⟨parents, verbose, mode, opts.operands⟩

#guard parse ["first", "-m888", "--mode=00777", "-p", "--", "-v"] =
  .ok ⟨true, false, some 0o777, ["first", "-v"]⟩
#guard parse ["--parents", "-v", "dir///"] = .ok ⟨true, true, none, ["dir///"]⟩
#guard parse ["-m", "0", "d"] = .ok ⟨false, false, some 0, ["d"]⟩
#guard parse ["-m700", "--mode=1000"] = .error (.invalidMode "1000")
#guard parse ["--mode=", "dir"] = .error (.invalidMode "")
#guard parse ["-m78", "dir"] = .error (.invalidMode "78")
#guard parse ["-m888", "--mode"] = .error (.option "missing value for --mode")
#guard parse ["-p"] = .error .missingOperand
#guard parse ["-vp", "a/b", "--", "-pv"] = .ok ⟨true, true, none, ["a/b", "-pv"]⟩
#guard parse ["-pvm", "u=rwx,go=", "tree"] = .ok ⟨true, true, some 0o700, ["tree"]⟩
#guard parse ["-vmgo-w", "d"] 0o077 = .ok ⟨false, true, some 0o755, ["d"]⟩
#guard parse ["--mode", "-vp", "d"] = .error (.invalidMode "-vp")
#guard permissions "u=rwX,g=u,o=" 0o077 == some 0o770
#guard permissions "=rwx" 0o027 == some 0o750
#guard permissions "a=rwx,+t" 0o077 == some 0o1777
#guard parse ["-pvmg+s", "new/child"] = .error (.invalidMode "g+s")
#guard permissions "u-s" 0 == none

/-- Intermediate directories allow their owner to create the next component. -/
def parentMode (mask : Nat) : Nat :=
  (0o777 ^^^ (mask &&& 0o777)) ||| 0o300

theorem parentMode_bit (mask i : Nat) (valid : (0o777 : Nat).testBit i = true) :
    (parentMode mask).testBit i = (!mask.testBit i || (0o300 : Nat).testBit i) := by
  cases h : mask.testBit i <;> simp [parentMode, valid, h]

#guard parentMode 0o027 == 0o750
#guard parentMode 0o377 == 0o700

-- Keep the kernel's ordinary creation mode and default ACLs when possible.
private def tryCreate (path : String) (mode : Option UInt32) : IO (Option String) := do
  if let some bits := mode then return ← Filesystem.mkdirMode path bits
  try
    IO.FS.createDir path
    return none
  catch e =>
    if let .alreadyExists .. := e then return some (describeError e)
    throw e

private def createOne (prog path : String) (opts : Options) (mode : Option UInt32)
    (ancestor : Bool) : IO Bool := do
  try
    if let some reason ← tryCreate path mode then
      if opts.parents then
        let entry := System.FilePath.mk path
        if ← entry.isDir then return true
        -- Preserve EEXIST for dangling symlinks and for the operand itself.
        if ancestor then
          if ← entry.pathExists then throw (IO.userError "Not a directory")
      throw (IO.userError reason)
    if opts.verbose then
      IO.println s!"{prog}: created directory {shellQuotePath path (← unicodeLocale)}"
    return true
  catch e =>
    let reason := match e with
      | .inappropriateType .. => "Not a directory"
      | _ => describeError e
    reportError prog s!"cannot create directory {← linkQuote path}: {reason}"
    return false

private def createOperand (prog operand : String) (opts : Options)
    (parentBits : Option UInt32) : IO Bool := do
  if opts.parents then
    -- Keep each spelling for verbose output. Never collapse .. through a symlink.
    let mut path := ""
    for part in ((stripTrailingSlashes operand).splitOn "/").dropLast do
      path := path ++ part
      unless part.isEmpty do
        unless ← createOne prog path opts parentBits true do return false
      path := path.push '/'
  createOne prog operand opts opts.mode false

private def create (prog : String) (opts : Options) (mask : Nat) : IO UInt32 := do
  let parentBits := if mask &&& 0o300 == 0 then none else some (parentMode mask).toUInt32
  let mut status := exitOk
  for d in opts.operands do
    unless ← createOperand prog d opts parentBits do status := exitFail
  return status

end Mkdir

/-- `mkdir [-pv] [-m MODE] DIRECTORY...` -/
def runMkdir : Applet := fun prog args => do
  let usage := "mkdir [-pv] [-m MODE] DIRECTORY..."
  if let some code ← handleMetaFlags prog usage args then return code
  let mask := (← Filesystem.currentMask).toNat
  match Mkdir.parse args mask with
  | .ok opts => Mkdir.create prog opts mask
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
