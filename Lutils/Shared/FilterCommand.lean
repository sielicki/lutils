-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Compression
import Lutils.Shared.TextApplet

namespace Lutils.Compression

inductive Action where
  | encode | decode | cat
  deriving BEq

/-- Filter to stdout only. Leave named inputs intact and reject requests
for in-place replacement before opening the first file. -/
def command (codec : Compression) (action : Action) : Applet :=
    TextApplet.run "[OPTIONS] [-c FILE...]" fun args => do
  let (options, positional) := splitDoubleDash args
  let mut files := #[]
  let mut stdout := action == .cat
  let mut encode := action == .encode
  let mut testOnly := false
  for arg in options do
    match arg with
    | "--stdout" | "--to-stdout" => stdout := true
    | "--decompress" | "--uncompress" => encode := false
    | "--test" =>
      testOnly := true
      encode := false
    | _ =>
      if arg.startsWith "-" && arg != "-" then
        for flag in arg.toList.tail do
          match flag with
          | 'c' => stdout := true
          | 'd' => encode := false
          | 't' =>
            testOnly := true
            encode := false
          | 'k' => pure ()
          | _ => throw (IO.userError s!"unsupported option: -{flag}")
      else files := files.push arg
  let operands := operandsOrStdin (files.toList ++ positional)
  if !stdout && !testOnly && operands.any (· != "-") then
    throw (IO.userError "use -c to write named inputs to stdout")
  for path in operands do
    let bytes ← readOperandBytes path
    -- LZMA-alone has no magic. Its decoder checks the properties and dictionary size.
    if !encode && codec != .lzma && detect bytes != codec then
      throw (IO.userError s!"{path}: invalid compressed input")
    let output ← codec.apply bytes encode
    unless testOnly do writeStdout output
  return exitOk

end Lutils.Compression
