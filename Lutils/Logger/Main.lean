-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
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

structure Command where
  socketPath : String
  tag : Option Tag
  level : Fin 8
  mirror : Bool
  message : Option String

open scoped TextApplet in
def parse (args : List String) : Except String Command := do
  let opts ← cli% args ["-s", "-t" : required, "-p" : required, "-u" : required]
  let level ← parseLevel (opts.get "-p" "notice")
  let tag ← (opts.options.find? (·.1 == "-t")).mapM (fun kv => parseTag kv.2)
  return {
    socketPath := opts.get "-u" "/dev/log"
    tag := tag
    level := level
    mirror := opts.has "-s"
    message := if opts.operands.isEmpty then none else some (" ".intercalate opts.operands)
  }

def lineMessage (line : String) : Option String :=
  let text := ((line.dropSuffix? "\n").map String.Slice.copy).getD line
  if text = "" then none else some text

/-- A message from stdin keeps all input except a possible final newline. -/
theorem lineMessage_source {line text : String} (h : lineMessage line = some text) :
    text ≠ "" ∧ (line = text ∨ line = text ++ "\n") := by
  dsimp only [lineMessage] at h
  split at h
  · contradiction
  · cases h
    refine ⟨by assumption, ?_⟩
    cases hdrop : line.dropSuffix? "\n" with
    | none => left; rfl
    | some stem =>
      right
      have hslice : line.toSlice.dropSuffix? "\n" = some stem := by simpa using hdrop
      simpa using String.Slice.eq_append_of_dropSuffix?_string_eq_some hslice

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
#guard (parse []).toOption.any fun c =>
  c.socketPath == "/dev/log" && c.tag.isNone && c.level == 5 && !c.mirror && c.message.isNone
#guard match parse ["-s", "-tapp", "-puser.info", "-u", "log", "--", "100%", "--help"] with
  | .ok c => c.socketPath == "log" && c.tag.map Subtype.val == some "app" && c.level == 6 &&
      c.mirror && c.message == some "100% --help"
  | _ => false
#guard (parse [""]).toOption.any fun c => c.message == some ""
#guard (parse ["-t", ""]).toOption.isNone
#guard (parse ["-p"]).toOption.isNone
#guard lineMessage "\n" == none
#guard lineMessage " 雪\r\n" == some " 雪\r"
#guard lineMessage "last" == some "last"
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
  let cmd ← IO.ofExcept (Logger.parse args)
  let tag ← match cmd.tag with
    | some tag => pure tag
    | none => do IO.ofExcept (Logger.parseTag (← Posix.identity "user"))
  let emit := logMessage cmd.socketPath tag cmd.level cmd.mirror
  if let some message := cmd.message then
    emit message
  else
    let input ← IO.getStdin
    repeat
      let line ← input.getLine
      if line.isEmpty then break
      if let some message := Logger.lineMessage line then emit message
  return exitOk

abbrev LoggerApplet := AppletTag "logger" runLogger

end Lutils
