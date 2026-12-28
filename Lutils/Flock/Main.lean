-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

namespace Flock

/-- Exclusive upper bound for nonnegative descriptors passed as C int. -/
abbrev descriptorLimit : Nat := Int32.maxValue.toInt.toNat + 1

inductive Mode where
  | exclusive | shared | unlock
  deriving BEq

inductive Target where
  | descriptor (fd : Fin descriptorLimit)
  | command (path cmd : String) (argv : List String)
  deriving BEq

structure Invocation where
  mode : Mode
  nonblock : Bool
  target : Target
  deriving BEq

private def invalid := "invalid arguments (see --help)"

def parseTarget : List String → Except String Target
  | [] => .error invalid
  | [arg] =>
    match parseNumber arg with
    | .error msg => .error msg
    | .ok fd =>
      if h : fd < descriptorLimit then .ok (.descriptor ⟨fd, h⟩) else .error invalid
  | path :: cmd :: argv =>
    if cmd = "-c" ∨ cmd = "--command" then
      match argv with
      | [script] => .ok (.command path "/bin/sh" ["-c", script])
      | _ => .error invalid
    else .ok (.command path cmd argv)

/-- The inherited descriptor must fit a signed C int without truncation. -/
theorem parseTarget_descriptor_iff (arg : String) (fd : Fin descriptorLimit) :
    parseTarget [arg] = .ok (.descriptor fd) ↔ arg.toNat? = some fd.val := by
  rw [parseTarget, ← parseNumber_toOption]
  rcases fd with ⟨n, hn⟩
  cases parseNumber arg with
  | error => simp [Except.toOption]
  | ok value =>
    simp only [Except.toOption]
    split <;> simp <;> omega

private structure Flags where
  mode : Option Mode := none
  nonblock : Bool := false

private def Flags.select (flags : Flags) (mode : Mode) : Except String Flags :=
  if flags.mode.any (· != mode) then .error invalid
  else .ok { flags with mode := some mode }

private def Flags.short (flags : Flags) : Char → Except String Flags
  | 's' => flags.select .shared
  | 'x' => flags.select .exclusive
  | 'u' => flags.select .unlock
  | 'n' => .ok { flags with nonblock := true }
  | _ => .error invalid

private def Flags.option (flags : Flags) : String → Except String Flags
  | "--shared" => flags.short 's'
  | "--exclusive" => flags.short 'x'
  | "--unlock" => flags.short 'u'
  | "--nonblock" => flags.short 'n'
  | arg => arg.toList.tail.foldlM Flags.short flags

/-- Stop at the first operand so the child's flags belong to the child. -/
def parse (args : List String) : Except String Invocation := do
  let (opts, rest) := args.span (fun s => s.startsWith "-" && s != "-" && s != "--")
  let flags ← opts.foldlM Flags.option {}
  let operands := match rest with
    | "--" :: tail => tail
    | _ => rest
  return ⟨flags.mode.getD .exclusive, flags.nonblock, ← parseTarget operands⟩

#guard (parse ["-sn", "--shared", "lock", "cmd", "-x", "--help"]).toOption ==
  some ⟨.shared, true, .command "lock" "cmd" ["-x", "--help"]⟩
#guard (parse ["--", "-n", "--command", "exit 7"]).toOption ==
  some ⟨.exclusive, false, .command "-n" "/bin/sh" ["-c", "exit 7"]⟩
#guard (parse ["--unlock", "2147483647"]).toOption ==
  some ⟨.unlock, false, .descriptor 2147483647⟩
#guard (parse ["2147483648"]).toOption.isNone
#guard (parse ["-s", "--exclusive", "3"]).toOption.isNone
#guard (parse ["-unx", "3"]).toOption.isNone
#guard (parse ["--unknown", "3"]).toOption.isNone
#guard (parse ["lock", "-c", "echo", "extra"]).toOption.isNone
#guard match parse ["bad"] with
  | .error msg => msg == "invalid number: bad"
  | _ => false

end Flock

-- An inherited descriptor must keep the caller's open file description.
-- Reopening its /proc/self/fd entry would lock an unrelated description.
@[extern "lu_flock_fd"] private opaque flockDescriptor
    (fd : UInt32) (shared unlock nonblock : Bool) : IO Bool

private def openLockFile (path : String) : IO IO.FS.Handle := do
  try IO.FS.Handle.mk path .read
  catch e =>
    let .noFileOrDirectory .. := e | throw e
    IO.FS.Handle.mk path .append

private def lockedCommand (cmd : String) (argv : List String) : IO UInt32 := do
  try
    let child ← IO.Process.spawn { cmd, args := argv.toArray }
    return ← child.wait
  catch e =>
    reportFileError "flock" cmd e
    if let .noFileOrDirectory .. := e then return 127
    return 126

def runFlock : Applet := linuxApplet
    "flock [-sxun] (FD | FILE COMMAND [ARG]... | FILE -c SCRIPT)" fun args => do
  let ⟨mode, nonblock, target⟩ ← IO.ofExcept (Flock.parse args)
  match target with
  | .descriptor fd =>
    let ok ← flockDescriptor fd.val.toUInt32 (mode == .shared) (mode == .unlock) nonblock
    return if ok then exitOk else exitFail
  | .command path cmd argv =>
    let file ← openLockFile path
    if mode == .unlock then file.unlock
    else if nonblock then
      unless ← file.tryLock (mode == .exclusive) do return exitFail
    else file.lock (mode == .exclusive)
    try
      lockedCommand cmd argv
    finally
      file.unlock

abbrev FlockApplet := AppletTag "flock" runFlock

end Lutils
