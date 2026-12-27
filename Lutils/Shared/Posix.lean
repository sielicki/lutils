-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.Common
import Lutils.Shared.ProofGuard

namespace Lutils.Posix

@[extern "lu_identity"] opaque identity (field : @& String) : IO String

/-- Centralize help, version, and reporting of errors from the OS. -/
def command (usage : String) (body : List String → IO Unit) : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog usage (args.take 1) then return code
  try
    body args
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

def invalid {α : Type} (message : String) : IO α := throw (IO.userError message)

def fieldCommand (name field : String) : Applet :=
  command name fun args => do
    if !args.isEmpty then invalid "unexpected operand"
    IO.println (← identity field)

@[extern "lu_chown"] opaque setOwner (path user group : @& String) : IO Unit
@[extern "lu_chmod"] opaque setMode (path : @& String) (mode : UInt32) : IO Unit
@[extern "lu_fifo"] opaque makeFifo (path : @& String) : IO Unit

def forPaths (args : List String) (act : String → IO Unit) : IO Unit := do
  let (before, after) := splitDoubleDash args
  if before.any (fun p => p.startsWith "-" && p != "-") then invalid "unsupported option"
  if before.isEmpty && after.isEmpty then invalid "missing file operand"
  for path in before ++ after do
    try act path
    catch e => invalid s!"{path}: {describeError e}"

@[extern "lu_groups"] opaque groupIds : IO String
@[extern "lu_group_name"] opaque groupName (id : UInt32) : IO String
@[extern "lu_statvfs"] opaque fsInfo (path : @& String) : IO String
@[extern "lu_sync_all"] opaque syncAll : IO Unit
@[extern "lu_fsync"] opaque syncFile (path : @& String) : IO Unit

@[extern "lu_account_info"] opaque accountInfo (name : @& String) : IO String
@[extern "lu_sessions"] opaque readSessions (path : @& String) : IO (Array String)

def sessions (args : List String) (history : Bool) : IO (List String) := do
  let path ← match args with
    | [] =>
        let file : System.FilePath := if history then "/var/log/wtmp" else "/var/run/utmp"
        if !(← file.pathExists) then return []
        pure file.toString
    | [file] => pure file
    | _ => invalid "expected a single login database"
  return (← readSessions path).toList

@[extern "lu_kill"] opaque sendSignal (pid sig : UInt32) : IO Unit
@[extern "lu_priority"] opaque setPriority (pid shifted : UInt32) : IO Unit

-- After the parser has checked its range, reduce equality at the native
-- boundary to an equality of naturals. The range hypothesis discharges both.
local macro "checked_uint32 " n:term " using " h:ident : tactic =>
  `(tactic| (
    have fits : (Nat.toUInt32 $n).toNat = $n :=
      Nat.mod_eq_of_lt (show $n < 2 ^ 32 by omega)
    simp only [ite_eq_left $h, Except.ok.injEq, ← UInt32.toNat_inj, fits, Option.some.injEq]
    omega))

def parseProcessId (raw : String) : Except String UInt32 :=
  match raw.toNat? with
  | none => .error "expected a positive PID"
  | some n =>
    if 0 < n ∧ n ≤ 2147483647 then .ok n.toUInt32
    else .error "invalid PID"

/-- The native PID is positive, fits a signed 32-bit integer, and preserves the input value. -/
theorem parseProcessId_iff (raw : String) (pid : UInt32) :
    parseProcessId raw = .ok pid ↔
      raw.toNat? = some pid.toNat ∧ 0 < pid.toNat ∧ pid.toNat ≤ 2147483647 := by
  unfold parseProcessId
  cases raw.toNat? with
  | none => simp
  | some n =>
    by_cases h : 0 < n ∧ n ≤ 2147483647
    · checked_uint32 n using h
    · simp [h]
      omega

#guard parseProcessId "bad" = .error "expected a positive PID"
#guard parseProcessId "0" = .error "invalid PID"
#guard parseProcessId "1" = .ok 1
#guard parseProcessId "2147483647" = .ok 2147483647
#guard parseProcessId "2147483648" = .error "invalid PID"

def priorityValue? (level : String) : Option Int :=
  let raw := if level.startsWith "+" then (level.drop 1).copy else level
  raw.toInt?

def parsePriority (level : String) : Except String UInt32 :=
  match priorityValue? level with
  | none => .error "expected a priority"
  | some n =>
    if -20 ≤ n ∧ n ≤ 19 then .ok (n + 20).toNat.toUInt32
    else .error "priority out of range"

/-- Subtracting 20 in the native adapter recovers exactly the requested nice value. -/
theorem parsePriority_iff (level : String) (shifted : UInt32) :
    parsePriority level = .ok shifted ↔
      priorityValue? level = some ((shifted.toNat : Int) - 20) ∧ shifted.toNat ≤ 39 := by
  unfold parsePriority
  cases priorityValue? level with
  | none => simp
  | some n =>
    by_cases h : -20 ≤ n ∧ n ≤ 19
    · checked_uint32 (n + 20).toNat using h
    · simp [h]
      omega

#guard parsePriority "+" = .error "expected a priority"
#guard parsePriority "-21" = .error "priority out of range"
#guard parsePriority "-20" = .ok 0
#guard parsePriority "0" = .ok 20
#guard parsePriority "+19" = .ok 39
#guard parsePriority "20" = .error "priority out of range"

private def signals : List (String × Nat) :=
  [("HUP", 1), ("INT", 2), ("QUIT", 3), ("KILL", 9), ("PIPE", 13),
   ("ALRM", 14), ("TERM", 15)]

/-- The small process utilities accept a SIG prefix on names and numbers.
The standalone kill command has its own, stricter rules for numeric signals. -/
def signalCode? (raw : String) : Option Nat :=
  let name := raw.toUpper
  let key := if name.startsWith "SIG" then (name.drop 3).copy else name
  key.toNat? <|> signals.lookup key

def parseSignalNumber (raw : String) : Except String UInt32 :=
  match signalCode? raw with
  | some n => if n ≤ 64 then .ok n.toUInt32 else .error "unknown signal"
  | none => .error "unknown signal"

/-- The native signal number is in range and equals the unbounded parsed value. -/
theorem parseSignalNumber_iff (raw : String) (sig : UInt32) :
    parseSignalNumber raw = .ok sig ↔ signalCode? raw = some sig.toNat ∧ sig.toNat ≤ 64 := by
  unfold parseSignalNumber
  cases signalCode? raw with
  | none => simp
  | some n =>
    by_cases h : n ≤ 64
    · checked_uint32 n using h
    · simp [h]
      omega

#guard parseSignalNumber "sigint" = .ok 2
#guard parseSignalNumber "SIG9" = .ok 9
#guard parseSignalNumber "0" = .ok 0
#guard parseSignalNumber "64" = .ok 64
#guard parseSignalNumber "65" = .error "unknown signal"
#guard parseSignalNumber "4294967296" = .error "unknown signal"
#guard parseSignalNumber "SIG" = .error "unknown signal"

#guard_proofs parseProcessId_iff, parsePriority_iff, parseSignalNumber_iff

@[extern "lu_get_priority"] opaque getPriority (pid : UInt32) : IO Int

inductive Launch where
  | nice (shifted : UInt32)
  | setsid (forceFork : Bool)
  | setpgid (foreground : Bool)
  | nohup
  | chroot (dir : String)

-- For chroot, option parsing already ended at NEWROOT.
private def Launch.operands : Launch → List String → List String
  | .chroot _, args => args
  | _, "--" :: cmd => cmd
  | _, args => args

private def Launch.validPriority : Launch → Bool
  | .nice shifted => shifted ≤ 39
  | _ => true

def Launch.argv (request : Launch) (args : List String) : Except String (Array String) :=
  match request.operands args with
  | [] => .error "missing command"
  | program :: rest =>
    if request.validPriority then .ok (program :: rest).toArray
    else .error "bad priority adjustment"

/-- Every successful launch supplies argv[0], including after a separator. -/
theorem Launch.argv_nonempty (request : Launch) (args : List String) (cmd : Array String)
    (h : request.argv args = .ok cmd) : 0 < cmd.size := by
  unfold Launch.argv at h
  split at h
  · contradiction
  · split at h
    · cases h
      simp
    · contradiction

#guard_proofs Launch.argv_nonempty
#guard Launch.nohup.argv [] = .error "missing command"
#guard (Launch.setsid true).argv ["--"] = .error "missing command"
#guard (Launch.setpgid false).argv ["--", "cmd", "--"] = .ok #["cmd", "--"]
#guard (Launch.nice 20).argv ["--", "--", ""] = .ok #["--", ""]
#guard (Launch.nice 40).argv ["cmd"] = .error "bad priority adjustment"
#guard (Launch.nice 40).argv [] = .error "missing command"
#guard (Launch.chroot "/").argv ["--", "cmd"] = .ok #["--", "cmd"]

@[extern "lu_exec_nice"] private opaque execNice (shifted : UInt32) (args : @& Array String) : IO Unit
@[extern "lu_exec_setsid"] private opaque execSetsid
    (forceFork : Bool) (args : @& Array String) : IO Unit
@[extern "lu_exec_setpgid"] private opaque execSetpgid
    (foreground : Bool) (args : @& Array String) : IO Unit
@[extern "lu_exec_nohup"] private opaque execNohup (args : @& Array String) : IO Unit
@[extern "lu_exec_chroot"] private opaque execChroot (dir : @& String) (args : @& Array String) : IO Unit

def launch (request : Launch) (args : List String) : IO Unit := do
  let cmd ← IO.ofExcept (request.argv args)
  match request with
  | .nice shifted => execNice shifted cmd
  | .setsid forceFork => execSetsid forceFork cmd
  | .setpgid foreground => execSetpgid foreground cmd
  | .nohup => execNohup cmd
  | .chroot dir => execChroot dir cmd

@[extern "lu_blockdev"] opaque deviceQuery (query dev : @& String) : IO String
@[extern "lu_mount_op"] opaque mountOp (op path : @& String) : IO Unit

@[extern "lu_terminal"] opaque terminal (op : @& String) : IO String

@[extern "lu_access_acl"] opaque accessAcl (path spec : @& String) : IO String

def replaceAcl (spec : String) (paths : List String) : IO Unit := do
  if spec.isEmpty || spec.startsWith "-" then invalid "expected a complete access ACL"
  forPaths paths fun path => discard (accessAcl path spec)

@[extern "lu_account_shell"] opaque accountShell (mode name cmd : @& String) : IO Unit

end Lutils.Posix
