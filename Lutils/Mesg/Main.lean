-- SPDX-License-Identifier: Apache-2.0
/- mesg [-v|--verbose] [--] [y|n] queries or sets write access on the first standard terminal. -/
import Lutils.Shared.Common

namespace Lutils
namespace Mesg

-- Tags match the standard descriptor numbers on POSIX systems.
private inductive Stream where
  | stdin | stdout | stderr

@[extern "lu_tty_mode"] private opaque ttyMode (stream : Stream) : IO (Option Nat)
@[extern "lu_tty_chmod"] private opaque setMode (stream : Stream) (mode : UInt32) : IO Unit

def parse (args : List String) : Except String (Bool × Option Bool) := do
  let (before, after) := splitDoubleDash args
  let (flags, operands) := before.partition (fun arg => arg == "-v" || arg == "--verbose")
  let request ← match operands ++ after with
    | [] => pure none
    | ["y"] => pure (some true)
    | ["n"] => pure (some false)
    | _ => throw "expected y or n"
  return (!flags.isEmpty, request)

def allowed (mode : Nat) : Bool := mode.testBit 4 || mode.testBit 1

/-- Grant group write access or revoke both group and other write access. -/
def permissions (mode : Nat) (allow : Bool) : Nat :=
  if allow then (mode &&& 0o777) ||| 0o020 else mode &&& 0o755

theorem permissions_allowed (mode : Nat) (allow : Bool) :
    allowed (permissions mode allow) = allow := by
  have grant : (0o020 : Nat).testBit 4 = true := by decide
  have group : (0o755 : Nat).testBit 4 = false := by decide
  have other : (0o755 : Nat).testBit 1 = false := by decide
  cases allow <;> simp [permissions, allowed, *]

#guard (parse ["-v", "--", "n"]).toOption == some (true, some false)
#guard (parse ["--", "-v"]).toOption.isNone
#guard allowed 0o602
#guard permissions 0o602 true == 0o622
#guard permissions 0o622 false == 0o600

private def access (request : Option Bool) : IO (Option Bool) := do
  for stream in [Stream.stdin, .stdout, .stderr] do
    if let some mode ← ttyMode stream then
      let some allow := request | return some (allowed mode)
      setMode stream (permissions mode allow).toUInt32
      return some allow
  return none

end Mesg

def runMesg : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "mesg [-v|--verbose] [--] [y|n]" args then return code
  try
    let (verbose, request) ← IO.ofExcept (Mesg.parse args)
    let some allowed ← Mesg.access request | do
      if verbose then reportError prog "no tty"
      return exitUsage
    if request.isNone then
      IO.println (if allowed then "is y" else "is n")
    else if verbose then
      let access := if allowed then "allowed" else "denied"
      IO.println s!"write access to your terminal is {access}"
    return if allowed then exitOk else exitFail
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Standalone entry point for `mesg`. -/
abbrev MesgApplet := AppletTag "mesg" runMesg

end Lutils
