-- SPDX-License-Identifier: Apache-2.0
/- Usage: dmesg [-r|--raw | -t|--notime | --time-format=notime] (-F|--file) FILE -/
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

private inductive DmesgMode where
  | normal | raw | notime

private def timeFormat (value : String) : IO DmesgMode :=
  match value with
  | "notime" => pure .notime
  | "ctime" | "delta" | "reltime" | "iso" =>
      throw (IO.userError s!"unsupported time format: {value}")
  | _ => throw (IO.userError s!"unknown time format: {value}")

private def parseMode (flags : List String) : IO DmesgMode :=
  match flags with
  | [] => pure .normal
  | ["-r"] | ["--raw"] => pure .raw
  | ["-t"] | ["--notime"] => pure .notime
  | ["--time-format", value] => timeFormat value
  | [flag] =>
      if flag.startsWith "--time-format=" then timeFormat (flag.drop "--time-format=".length).copy
      else usageError
  | _ => usageError

def runDmesg : Applet := linuxApplet "dmesg [-r | -t | --time-format=notime] -F FILE" fun args => do
  let (flags, path) := match args with
    | "-F" :: file :: tail | "--file" :: file :: tail => (tail, some file)
    | ["--time-format", value, "-F", file] | ["--time-format", value, "--file", file] =>
        (["--time-format", value], some file)
    | [flag, "-F", file] | [flag, "--file", file] => ([flag], some file)
    | _ => (args, none)
  let mode ← parseMode flags
  let some path := path | throw (IO.userError "live kernel logs unavailable, use --file FILE")
  match mode with
  | .raw => writeStdout (← readOperandBytes path)
  | .normal | .notime =>
    let (lines, trailing) := linesOf (← readOperandText path)
    let render := if let .notime := mode then stripTimestamp ∘ stripPriority else stripPriority
    putStr (unlinesOf (lines.map render) trailing)
  return exitOk

abbrev DmesgApplet := AppletTag "dmesg" runDmesg

end Lutils
