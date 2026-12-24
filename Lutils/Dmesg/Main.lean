import Lutils.Shared.Linux

namespace Lutils

open Linux

private def stripPriority (line : String) : String :=
  if line.startsWith "<" then
    match (line.drop 1).copy.splitOn ">" with
    | level :: body :: rest =>
        if level.toNat?.isSome then ">".intercalate (body :: rest) else line
    | _ => line
  else line

def runDmesg : Applet := linuxApplet "dmesg [-r] -F FILE" fun args => do
  let (raw, rest) := match args with
    | "-r" :: tail | "--raw" :: tail => (true, tail)
    | _ => (false, args)
  let path ← match rest with
    | ["-F", file] | ["--file", file] => pure file
    | [] => throw (IO.userError "live kernel logs unavailable, use --file FILE")
    | _ => usageError
  if raw then
    writeStdout (← readOperandBytes path)
  else
    let (lines, trailing) := linesOf (← readOperandText path)
    putStr (unlinesOf (lines.map stripPriority) trailing)
  return exitOk

abbrev DmesgApplet := AppletTag "dmesg" runDmesg

end Lutils
