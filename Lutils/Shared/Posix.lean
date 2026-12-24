import Lutils.Shared.Common

namespace Lutils.Posix

@[extern "lu_identity"] opaque identity (field : @& String) : IO String

/-- Centralize help, version, and reporting of errors from the OS. -/
def command (usage : String) (body : List String → IO Unit) : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog usage args then return code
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

end Lutils.Posix

namespace Lutils.Posix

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

end Lutils.Posix

namespace Lutils.Posix

@[extern "lu_groups"] opaque groupIds : IO String
@[extern "lu_group_name"] opaque groupName (id : UInt32) : IO String
@[extern "lu_statvfs"] opaque fsInfo (path : @& String) : IO String
@[extern "lu_sync_all"] opaque syncAll : IO Unit
@[extern "lu_fsync"] opaque syncFile (path : @& String) : IO Unit

end Lutils.Posix

namespace Lutils.Posix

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

end Lutils.Posix

namespace Lutils.Posix

@[extern "lu_kill"] opaque sendSignal (pid sig : UInt32) : IO Unit
@[extern "lu_priority"] opaque setPriority (pid shifted : UInt32) : IO Unit

def processId (raw : String) : IO UInt32 := do
  let some n := raw.toNat? | invalid "expected a positive PID"
  unless n > 0 && n <= 2147483647 do invalid "invalid PID"
  return n.toUInt32

def priority (level : String) : IO UInt32 := do
  let raw := if level.startsWith "+" then (level.drop 1).toString else level
  let some n := raw.toInt? | invalid "expected a priority"
  if n < -20 || n > 19 then invalid "priority out of range"
  return (n + 20).toNat.toUInt32

def changePriority (pid level : String) : IO Unit := do
  setPriority (← processId pid) (← priority level)

private def signals : List (String × UInt32) :=
  [("HUP", 1), ("INT", 2), ("QUIT", 3), ("KILL", 9), ("PIPE", 13),
   ("ALRM", 14), ("TERM", 15)]

def signalNumber (raw : String) : IO UInt32 := do
  let name := raw.toUpper
  let key := if name.startsWith "SIG" then (name.drop 3).toString else name
  if let some n := key.toNat? then
    if n <= 64 then return n.toUInt32
  let some (_, n) := signals.find? (fun pair => pair.1 == key) | invalid "unknown signal"
  return n

def signalArgs (args : List String) : IO Unit := do
  if args == ["-l"] then return ← IO.println (" ".intercalate (signals.map Prod.fst))
  let (raw, ids) := match args with
    | "-s" :: name :: ids => (name, ids)
    | flag :: ids => if flag.startsWith "-" then ((flag.drop 1).toString, ids) else ("TERM", args)
    | [] => ("TERM", [])
  if ids.isEmpty then invalid "missing process ID"
  let sig ← signalNumber raw
  let pids ← ids.mapM processId
  for pid in pids do sendSignal pid sig

end Lutils.Posix

namespace Lutils.Posix

@[extern "lu_nice"] opaque currentNice : IO String
@[extern "lu_launch"] private opaque exec (op option : @& String) (args : @& Array String) : IO Unit

def launch (op option : String) (args : List String) : IO Unit := do
  let cmd := if args.head? == some "--" then args.drop 1 else args
  if cmd.isEmpty then invalid "missing command"
  exec op option cmd.toArray

end Lutils.Posix

namespace Lutils.Posix

@[extern "lu_blockdev"] opaque deviceQuery (query dev : @& String) : IO String
@[extern "lu_mount_op"] opaque mountOp (op path : @& String) : IO Unit

end Lutils.Posix

namespace Lutils.Posix

@[extern "lu_terminal"] opaque terminal (op : @& String) : IO String

end Lutils.Posix

namespace Lutils.Posix

@[extern "lu_access_acl"] opaque accessAcl (path spec : @& String) : IO String

def replaceAcl (spec : String) (paths : List String) : IO Unit := do
  if spec.isEmpty || spec.startsWith "-" then invalid "expected a complete access ACL"
  forPaths paths fun path => discard (accessAcl path spec)

end Lutils.Posix

namespace Lutils.Posix

@[extern "lu_account_shell"] opaque accountShell (mode name cmd : @& String) : IO Unit

end Lutils.Posix
