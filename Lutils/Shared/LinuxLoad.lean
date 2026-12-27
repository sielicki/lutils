-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils.Linux

def loads : IO (List String) := do
  return (wordsOf (← textAt "/proc/loadavg")).take 3

def uptimeSeconds : IO Nat := do
  number (((← textAt "/proc/uptime").splitOn ".").headD "")

def elapsedText (seconds : Nat) : String :=
  let mins := seconds / 60
  let hours := mins / 60
  s!"up {hours / 24}d {hours % 24}h {mins % 60}m"

def uptimeSummary : IO String := do
  return (elapsedText (← uptimeSeconds)) ++ ", load average: " ++ ", ".intercalate (← loads)

end Lutils.Linux
