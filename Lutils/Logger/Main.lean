-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.DateFormat
import Lutils.Shared.Posix

namespace Lutils

@[extern "lu_log_datagram"] private opaque sendLog
    (socketPath : @& String) (data : @& ByteArray) : IO Unit

namespace Logger

def parseLevel (raw : String) : Except String (Fin 8) := do
  let level ← match raw.toLower.splitOn "." with
    | [level] | ["user", level] => pure level
    | facility :: _ => throw s!"unknown facility name: {facility}"
    | [] => throw "missing priority"
  match level with
    | "emerg" | "panic" | "0" => pure 0
    | "alert" | "1" => pure 1
    | "crit" | "2" => pure 2
    | "err" | "error" | "3" => pure 3
    | "warning" | "warn" | "4" => pure 4
    | "notice" | "5" => pure 5
    | "info" | "6" => pure 6
    | "debug" | "7" => pure 7
    | _ => throw s!"unknown priority name: {raw}"

/-- The only supported facility is LOG_USER. -/
def priority (level : Fin 8) : Nat := 8 + level.val

theorem priority_fields (level : Fin 8) :
    priority level / 8 = 1 ∧ priority level % 8 = level.val := by
  unfold priority
  omega

def validTag (t : String) : Bool := !(t.isEmpty || t.contains '\n' || t.contains '\r')

abbrev Tag := { t : String // validTag t }

def parseTag (t : String) : Except String Tag :=
  if h : validTag t then
    .ok ⟨t, h⟩
  else .error "invalid tag"

def packet (seconds : Int) (level : Fin 8) (text : String) : Except String String := do
  let stamp ← formatDate seconds "" "%b %e %T"
  return s!"<{priority level}>{stamp} {text}"

#guard (parseLevel "UsEr.WARN").toOption == some 4
#guard (parseLevel "panic").toOption == some 0
#guard (parseLevel "8").toOption.isNone
#guard match parseLevel "Mail.debug" with
  | .error msg => msg == "unknown facility name: mail"
  | _ => false
#guard (parseTag "").toOption.isNone
#guard (parseTag "bad\rtag").toOption.isNone
#guard (parseTag "tag\n").toOption.isNone
#guard (packet 0 6 "tag: 100%").toOption == some "<14>Jan  1 00:00:00 tag: 100%"

end Logger

private def logMessage (path : String) (tag : Logger.Tag) (level : Fin 8) (mirror : Bool)
    (message : String) : IO Unit := do
  let text := tag.val ++ ": " ++ message
  if mirror then IO.eprintln text
  let data ← IO.ofExcept (Logger.packet (← Calendar.now) level text)
  sendLog path data.toUTF8

def runLogger : Applet :=
    TextApplet.run "logger [-s] [-t TAG] [-p [user.]LEVEL] [-u SOCKET] [MESSAGE...]" fun args => do
  let opts ← IO.ofExcept (TextApplet.parseArgs args ["-s"] ["-t", "-p", "-u"])
  let level ← IO.ofExcept (Logger.parseLevel (opts.get "-p" "notice"))
  let rawTag ← if let some (_, value) := opts.options.find? (·.1 == "-t") then pure value
    else Posix.identity "user"
  let tag ← IO.ofExcept (Logger.parseTag rawTag)
  let emit := logMessage (opts.get "-u" "/dev/log") tag level (opts.has "-s")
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
