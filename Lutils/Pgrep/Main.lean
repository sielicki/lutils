import Lutils.Shared.Linux
import Lutils.Shared.LinuxProcess
import Lutils.Grep.Regex

namespace Lutils

open Linux

def runPgrep : Applet := linuxApplet "pgrep [-x] [-l] [-c] PATTERN" fun args => do
  let pattern :: revFlags := args.reverse | usageError
  if pattern.startsWith "-" then usageError
  unless revFlags.all (fun arg => ["-x", "-l", "-c"].contains arg) do usageError
  let regex ← match grepCompileRegex true pattern.toUTF8 with
    | .ok value => pure value
    | .error msg => throw (IO.userError msg)
  let self := (← IO.Process.getPID).toNat
  let mut count := 0
  for row in ← processes do
    if row.pid == self then continue
    let bytes := row.name.toUTF8
    let ok := if revFlags.contains "-x" then
      ({regex with startAnchor := true, endAnchor := true} : GrepRegex).matches bytes
      else regex.matches bytes
    if ok then
      count := count + 1
      unless revFlags.contains "-c" do
        IO.println (if revFlags.contains "-l" then s!"{row.pid} {row.name}" else toString row.pid)
  if revFlags.contains "-c" then IO.println count
  return if count == 0 then exitFail else exitOk

abbrev PgrepApplet := AppletTag "pgrep" runPgrep

end Lutils
