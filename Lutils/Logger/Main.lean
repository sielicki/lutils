-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.DateFormat
import Lutils.Shared.Posix

namespace Lutils

@[extern "lu_log_datagram"] private opaque sendLog
    (socketPath : @& String) (data : @& ByteArray) : IO Unit

private def logPriority (raw : String) : IO Nat := do
  let level ← match raw.toLower.splitOn "." with
    | [level] | ["user", level] => pure level
    | facility :: _ => throw (IO.userError s!"unknown facility name: {facility}")
    | [] => throw (IO.userError "missing priority")
  let severity ← match level with
    | "emerg" | "panic" | "0" => pure 0
    | "alert" | "1" => pure 1
    | "crit" | "2" => pure 2
    | "err" | "error" | "3" => pure 3
    | "warning" | "warn" | "4" => pure 4
    | "notice" | "5" => pure 5
    | "info" | "6" => pure 6
    | "debug" | "7" => pure 7
    | _ => throw (IO.userError s!"unknown priority name: {raw}")
  return 8 + severity  -- LOG_USER

private def logMessage (path tag : String) (priority : Nat) (mirror : Bool)
    (message : String) : IO Unit := do
  let text := tag ++ ": " ++ message
  if mirror then IO.eprintln text
  let stamp ← IO.ofExcept (formatDate (← Calendar.now) "" "%b %e %T")
  sendLog path (s!"<{priority}>{stamp} {text}").toUTF8

def runLogger : Applet :=
    TextApplet.run "logger [-s] [-t TAG] [-p [user.]LEVEL] [-u SOCKET] [MESSAGE...]" fun args => do
  let opts ← TextApplet.parse args ["-s"] ["-t", "-p", "-u"]
  let priority ← logPriority (opts.get "-p" "notice")
  let tag ← if let some (_, value) := opts.options.find? (·.1 == "-t") then pure value
    else Posix.identity "user"
  if tag.isEmpty || tag.contains '\n' || tag.contains '\r' then throw (IO.userError "invalid tag")
  let emit := logMessage (opts.get "-u" "/dev/log") tag priority (opts.has "-s")
  if opts.operands.isEmpty then
    let input ← IO.getStdin
    repeat
      let line ← input.getLine
      if line.isEmpty then break
      if line == "\n" then continue
      emit (if line.endsWith "\n" then (line.dropEnd 1).copy else line)
  else
    emit (" ".intercalate opts.operands)
  return exitOk

abbrev LoggerApplet := AppletTag "logger" runLogger

end Lutils
