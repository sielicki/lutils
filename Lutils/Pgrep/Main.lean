-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Linux
import Lutils.Shared.LinuxProcess
import Lutils.Grep.Regex

namespace Lutils

open Linux

namespace Pgrep

structure Query where
  pidfile : Option String
  parents : List String
  pattern : Option String
  full : Bool
  exactMatch : Bool
  listName : Bool
  countOnly : Bool

open scoped TextApplet in
def parse (args : List String) : Except String Query := do
  let invalid := "invalid arguments (see --help)"
  let .ok opts := cli% args ["-x", "-l", "-c", "-f", "--full", "-P" : required,
      "--parent" : required, "-F" : required, "--pidfile" : required] | throw invalid
  let mut pidfile := none
  let mut parents := []
  for (key, value) in opts.options.reverse do
    if key == "-F" || key == "--pidfile" then
      pidfile := some value
    else
      let ids ← (value.splitOn ",").mapM parseNumber
      parents := ids.map toString ++ parents
  let pattern ← match opts.operands with
    | [] => if parents.isEmpty && pidfile.isNone then throw invalid else pure none
    | [s] => pure (some s)
    | _ => throw invalid
  return {
    pidfile
    parents
    pattern
    full := opts.has "-f" || opts.has "--full"
    exactMatch := opts.has "-x"
    listName := opts.has "-l"
    countOnly := opts.has "-c"
  }

/-- procps reads a signed decimal long followed by whitespace or end of input. -/
def parsePid (line : String) : Option Int := do
  let token :: _ := wordsOf line | none
  let pid ← if token.startsWith "+" then Int.ofNat <$> (token.drop 1).copy.toNat?
    else token.toInt?
  guard (-9223372036854775808 ≤ pid ∧ pid ≤ 9223372036854775807)
  return pid

def eligible (self : Nat) (pid : Option Int) (parents : List String) (row : ProcessRow) : Bool :=
  (pid.isNone || pid == some (Int.ofNat row.pid)) &&
    (row.pid != self && (parents.isEmpty || parents.contains row.ppid))

/-- A PID file narrows the parent filter and can never select pgrep itself. -/
theorem eligible_pidfile_iff (self : Nat) (pid : Int) (parents : List String) (row : ProcessRow) :
    eligible self (some pid) parents row = true ↔
      pid = Int.ofNat row.pid ∧ row.pid ≠ self ∧ (parents = [] ∨ row.ppid ∈ parents) := by
  cases parents <;> simp [eligible]

/-- Join argv with spaces, preserving empty interior arguments. -/
def commandLine (raw : String) : String :=
  let text := (raw.dropEndWhile '\x00').copy
  if text.isEmpty then "-"
  else text.map fun c =>
    if c == '\x00' || c == '\n' then ' '
    else if c.toNat < 32 || c.toNat == 127 then '?'
    else c

#guard ((parse ["-Ftmp", "--pidfile=ids", "-f", "."]).toOption.bind (·.pidfile)) == some "ids"
#guard (parse ["-F"]).toOption.isNone
#guard parsePid " \t+007 extra" == some 7
#guard parsePid "7x" == none
#guard parsePid "9223372036854775808" == none
#guard commandLine "cat\x00\x00file\nname\x00" == "cat  file name"

private def readPidfile (path : String) : IO Int := do
  let input ← try
    if path == "-" then IO.getStdin
    else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk path .read
  catch e =>
    throw (IO.userError s!"Unable to open pidfile: {describeError e}")
  let invalid := IO.userError "pidfile not valid\nTry `pgrep --help' for more information."
  -- Match the bounded first line of procps without waiting for EOF on a pipe.
  let mut line := ""
  for _ in [:255] do
    let .ok bytes ← (input.read 1).toBaseIO | throw invalid
    let some b := bytes[0]? | break
    if b == 10 || b == 0 then break
    line := line.push (Char.ofNat b.toNat)
  let some pid := parsePid line | throw invalid
  return pid

private def readCommandLine (row : ProcessRow) : IO String := do
  let raw ← (IO.FS.readBinFile s!"/proc/{row.pid}/cmdline").toBaseIO
  if let .ok bytes := raw then
    unless bytes.isEmpty do return commandLine (decodeLossy bytes)
  return s!"[{row.name}]" ++ (if row.state == "Z" then " <defunct>" else "")

end Pgrep

def runPgrep : Applet := linuxApplet
    "pgrep [-x] [-l] [-c] [-f|--full] [-P PID[,PID...]] [-F|--pidfile FILE] [PATTERN]" fun args => do
  let query ← IO.ofExcept (Pgrep.parse args)
  let pid ← query.pidfile.mapM Pgrep.readPidfile
  let regex ← IO.ofExcept <| query.pattern.mapM fun pattern => do
    let re ← grepCompileRegex true pattern.toUTF8
    return if query.exactMatch then { re with startAnchor := true, endAnchor := true } else re
  let self := (← IO.Process.getPID).toNat
  let mut count := 0
  for row in ← processes do
    unless Pgrep.eligible self pid query.parents row do continue
    if let some re := regex then
      let text ← if query.full then Pgrep.readCommandLine row else pure row.name
      unless re.matches text.toUTF8 do continue
    count := count + 1
    unless query.countOnly do
      IO.println (if query.listName then s!"{row.pid} {row.name}" else toString row.pid)
  -- Procps warns only after a failed name search, exempting alternation and brackets.
  if let some pattern := query.pattern then
    if count == 0 && !query.full && pattern.utf8ByteSize > 15 &&
        !pattern.contains '|' && !pattern.contains '[' then
      reportError "pgrep" ("pattern that searches for process name longer than 15 characters " ++
        "will result in zero matches\nTry `pgrep -f' option to match against the complete command line.")
  if query.countOnly then IO.println count
  return if count == 0 then exitFail else exitOk

abbrev PgrepApplet := AppletTag "pgrep" runPgrep

end Lutils
