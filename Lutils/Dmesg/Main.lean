/- Usage: dmesg [-r|--raw | -t|--notime] (-F|--file) FILE -/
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

private def stripTimestamp (line : String) : String := Id.run do
  if !line.startsWith "[" then return line
  let stamp :: body :: rest := (line.drop 1).copy.splitOn "]" | return line
  let parts := (stamp.dropWhile (· == ' ')).copy.splitOn "."
  if parts.length > 2 || !parts.all (fun s => !s.isEmpty && s.toList.all Char.isDigit) then
    return line
  let message := "]".intercalate (body :: rest)
  return if message.startsWith " " then (message.drop 1).copy else message

def runDmesg : Applet := linuxApplet "dmesg [-r | -t] -F FILE" fun args => do
  let (flags, path) ← match args with
    | "-F" :: file :: tail | "--file" :: file :: tail => pure (tail, file)
    | [flag, "-F", file] | [flag, "--file", file] => pure ([flag], file)
    | [] | ["-r"] | ["--raw"] | ["-t"] | ["--notime"] =>
        throw (IO.userError "live kernel logs unavailable, use --file FILE")
    | _ => usageError
  match flags with
  | ["-r"] | ["--raw"] =>
    writeStdout (← readOperandBytes path)
  | [] | ["-t"] | ["--notime"] =>
    let (lines, trailing) := linesOf (← readOperandText path)
    let render := if flags.isEmpty then stripPriority else stripTimestamp ∘ stripPriority
    putStr (unlinesOf (lines.map render) trailing)
  | _ => usageError
  return exitOk

abbrev DmesgApplet := AppletTag "dmesg" runDmesg

end Lutils
