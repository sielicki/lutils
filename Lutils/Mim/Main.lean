-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

/-- Validate every target before starting the shell. The preamble can change
the positional parameters, so the shell must select the recipe afterwards. -/
private def mimScript (bytes : ByteArray) : Except String String := do
  let some spec := String.fromUTF8? bytes | throw "invalid specification encoding"
  if spec.contains '\x00' then throw "NUL in specification"
  let mut started := false
  let mut script := ""
  for raw in spec.splitOn "\n" do
    let line := raw.trimAscii.copy
    if line.isEmpty then continue
    if !line.endsWith ":" then
      script := script ++ line ++ "\n"
      continue
    let header := (line.dropEnd 1).copy
    let names := header.splitOn "|"
    for name in names do
      if name.isEmpty || !name.toList.all (fun c => c.isAlphanum || "-_.".contains c) then
        throw "expected a literal target name"
    if started then
      script := script ++ ";;\n"
    else
      -- BusyBox defaults to the entire first header, even for a list of aliases.
      script := script ++ "if [ \"$#\" -eq 0 ]; then set -- '" ++ header ++ "'; fi\n" ++
        "TARGET=\"$1\"\nshift\ncase \"$TARGET\" in\n"
      started := true
    script := script ++ "'" ++ String.intercalate "'|'" names ++ "')\n"
  unless started do throw "no targets in specification"
  return script ++ ";;\n*) printf 'Unknown command %s\\n' \"$TARGET\"\nexit 1\n;;\nesac\n"

private structure MimOptions where
  file : String
  flags : List String
  operands : List String

private def mimOptions (args : List String) : Except String MimOptions := do
  let (file, rest) ← match args with
    | ["-f"] => throw "missing specification file"
    | "-f" :: path :: more => pure (path, more)
    | _ => pure ("Mimfile", args)
  let (flags, tail) := rest.span (["-e", "-u", "-eu", "-ue"].contains ·)
  if let "--" :: operands := tail then return ⟨file, flags, operands⟩
  if tail.head?.any (·.startsWith "-") then throw "unsupported shell option"
  return ⟨file, flags, tail⟩

private def mimArguments (bytes : ByteArray) (flags operands : List String) :
    Except String (List String) :=
  (fun script => flags ++ ("-c" :: script :: "sh" :: operands)) <$> mimScript bytes

/-- Appending operands leaves the script and any validation error unchanged.
Even the target itself is a positional parameter. -/
theorem mimArguments_append (bytes : ByteArray) (flags args extra : List String) :
    mimArguments bytes flags (args ++ extra) =
      (· ++ extra) <$> mimArguments bytes flags args := by
  cases h : mimScript bytes <;> simp [mimArguments, h, List.append_assoc]

#guard (mimOptions ["-f", "tasks", "-eu", "--", "-c", "--help"]).toOption.any fun opts =>
  opts.file == "tasks" && opts.flags == ["-eu"] && opts.operands == ["-c", "--help"]
#guard (mimOptions ["-c", "echo"]).toOption.isNone
#guard mimScript "ok:\nexit 0\nbad|:\n".toUTF8 = .error "expected a literal target name"
#guard mimScript "echo no-target\n".toUTF8 = .error "no targets in specification"

private def mimRun (args : List String) : IO UInt32 := do
  let opts ← IO.ofExcept (mimOptions args)
  let bytes ← IO.FS.readBinFile opts.file
  let argv ← IO.ofExcept (mimArguments bytes opts.flags opts.operands)
  let child ← IO.Process.spawn {cmd := "/bin/sh", args := argv.toArray, stdin := .null}
  child.wait

def runMim : Applet := fun prog args =>
  TextApplet.run "mim [-f FILE] [-eu] [TARGET [ARG]...]" (fun _ => mimRun args) prog (args.take 1)

abbrev MimApplet := AppletTag "mim" runMim

end Lutils
