-- SPDX-License-Identifier: Apache-2.0
/- Usage: skill [-SIGNAL] -p PID | skill -l | skill --list -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- Standard Linux signals in number order, excluding signal zero. -/
private def skillSignalNames : List String :=
  ["HUP", "INT", "QUIT", "ILL", "TRAP", "ABRT", "BUS", "FPE",
   "KILL", "USR1", "SEGV", "USR2", "PIPE", "ALRM", "TERM", "STKFLT",
   "CHLD", "CONT", "STOP", "TSTP", "TTIN", "TTOU", "URG", "XCPU",
   "XFSZ", "VTALRM", "PROF", "WINCH", "POLL", "PWR", "SYS"]

def runSkill : Applet := command "skill [-SIGNAL] -p PID | skill -l | skill --list" fun args => do
  match args with
  | ["-l"] | ["--list"] =>
      IO.println (" ".intercalate (skillSignalNames.take 16))
      IO.println (" ".intercalate (skillSignalNames.drop 16))
  | [flag, "-p", pid] =>
      unless flag.startsWith "-" do invalid "expected -SIGNAL"
      let sig ← signalNumber (flag.drop 1).toString
      sendSignal (← processId pid) sig
  | ["-p", pid] => sendSignal (← processId pid) (← signalNumber "TERM")
  | _ => invalid "expected [-SIGNAL] -p PID, -l or --list"

/-- Standalone entry point for `skill`. -/
abbrev SkillApplet := AppletTag "skill" runSkill

end Lutils
