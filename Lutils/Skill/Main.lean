-- SPDX-License-Identifier: Apache-2.0
/- Usage: skill [-SIGNAL] -p PID | skill -l | skill --list -/
import Lutils.Shared.Posix
import Lutils.Shared.Signals

namespace Lutils

open Posix

def runSkill : Applet := command "skill [-SIGNAL] -p PID | skill -l | skill --list" fun args => do
  match args with
  | ["-l"] | ["--list"] =>
      IO.println (" ".intercalate (Signals.skillNames.take 16))
      IO.println (" ".intercalate (Signals.skillNames.drop 16))
  | [flag, "-p", pid] =>
      unless flag.startsWith "-" do invalid "expected -SIGNAL"
      let sig ← signalNumber (flag.drop 1).toString
      sendSignal (← processId pid) sig
  | ["-p", pid] => sendSignal (← processId pid) (← signalNumber "TERM")
  | _ => invalid "expected [-SIGNAL] -p PID, -l or --list"

/-- Standalone entry point for `skill`. -/
abbrev SkillApplet := AppletTag "skill" runSkill

end Lutils
