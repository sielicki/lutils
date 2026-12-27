-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Filesystem
import Lutils.Shared.Mode
import Lutils.Shared.PathQuote
import Lutils.Shared.Posix

namespace Lutils
namespace Mkfifo

open scoped TextApplet in
/-- The last mode option wins across both spellings, even after an operand. -/
def parse (args : List String) : Except String (Option Mode.Spec × List String) := do
  let opts ← cli% args ["-m" : required, "--mode" : required]
  if opts.operands.isEmpty then throw "missing operand\nTry 'mkfifo --help' for more information."
  let mode ← opts.options.head?.mapM fun (_, raw) => do
    -- Accept -m=640 while keeping the assignment in -m=rw.
    let value := if raw.startsWith "=" then
        let digits := (raw.drop 1).copy
        if !digits.isEmpty && digits.toList.all Char.isDigit then digits else raw
      else raw
    let .ok spec := Mode.parse value | throw "invalid mode"
    return spec
  return (mode, opts.operands)

/-- Symbolic changes start at a=rw. Only clauses with omitted classes use the
mask, and a FIFO never qualifies as a directory for conditional execute. -/
def permissions (spec : Mode.Spec) (mask : Nat) : Except String UInt32 :=
  let bits := spec.apply 0o666 mask false
  if bits ≤ 0o777 then .ok bits.toUInt32
  else .error "mode must specify only file permission bits"

/-- The native call receives exactly the evaluated permissions, with no special bits. -/
theorem permissions_ok (spec : Mode.Spec) (mask : Nat) (mode : UInt32)
    (h : permissions spec mask = .ok mode) :
    mode.toNat = spec.apply 0o666 mask false ∧ mode.toNat ≤ 0o777 := by
  simp only [permissions] at h
  split at h
  · cases h
    have fits : (spec.apply 0o666 mask false).toUInt32.toNat = spec.apply 0o666 mask false :=
      Nat.mod_eq_of_lt (show spec.apply 0o666 mask false < 2 ^ 32 by omega)
    exact ⟨fits, by omega⟩
  · contradiction

#guard_proofs permissions_ok

#guard (parse ["first", "-m888", "--mode=640", "--", "-m"]).toOption.any fun (mode, paths) =>
  paths == ["first", "-m"] && mode.any fun spec => (permissions spec 0o077).toOption == some 0o640
#guard (parse ["-m", "u=rw,g=r", "pipe"]).toOption.any fun (mode, _) =>
  mode.any fun spec => (permissions spec 0o077).toOption == some 0o646
#guard (parse ["--mode=", "pipe"]).toOption.isNone
#guard (parse ["pipe", "-m"]).toOption.isNone
#guard (parse ["--", "-m"]).toOption.any fun (mode, paths) => mode.isNone && paths == ["-m"]

open scoped Mode

#guard permissions (mode% "g=u,o=,a+X") 0o077 = .ok 0o660
#guard permissions (mode% "-w") 0o022 = .ok 0o466
#guard permissions (mode% "u+s") 0 = .error "mode must specify only file permission bits"

end Mkfifo

def runMkfifo : Applet := fun prog args => do
  let usage := "mkfifo [-m MODE|--mode=MODE] NAME..."
  if let some code ← handleMetaFlags prog usage (args.take 1) then return code
  try
    let (spec, paths) ← IO.ofExcept (Mkfifo.parse args)
    let mode ← spec.mapM fun s => do
      IO.ofExcept (Mkfifo.permissions s (← Filesystem.currentMask).toNat)
    let mut status := exitOk
    for path in paths do
      try Posix.makeFifo path mode
      catch e =>
        let name := shellQuotePath path (← unicodeLocale)
        reportError prog s!"cannot create fifo {name}: {describeError e}"
        status := exitFail
    return status
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `mkfifo`. -/
abbrev MkfifoApplet := AppletTag "mkfifo" runMkfifo

end Lutils
