-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

/-- Select a single literal target before running any of the caller's script.
A Mimfile may initialize shell variables before its first target. -/
private def mimRecipe (spec : String) (requested : Option String) : Except String (String × String) := do
  let mut target := requested.getD ""
  let mut started := false
  let mut active := false
  let mut found := false
  let mut setup := ""
  let mut body := ""
  for raw in spec.splitOn "\n" do
    let line := raw.trimAscii.copy
    if line.isEmpty then continue
    if line.endsWith ":" then
      let names := (line.dropEnd 1).copy.splitOn "|"
      for name in names do
        if name.isEmpty || !name.toList.all (fun c => c.isAlphanum || "-_.".contains c) then
          throw "expected a literal target name"
      if !started && requested.isNone then target := names.headD ""
      started := true
      active := !found && names.contains target
      if active then found := true
    else if !started then
      setup := setup ++ line ++ "\n"
    else if active then
      body := body ++ line ++ "\n"
  unless started do throw "no targets in specification"
  if !found then body := "printf 'Unknown command %s\\n' \"$TARGET\"\nexit 1\n"
  return (target, setup ++ "TARGET=\"$1\"\nshift\n" ++ body)

private structure MimOptions where
  file : String
  flags : Array String
  operands : List String

private def mimOptions (args : List String) : Except String MimOptions := do
  let mut file := "Mimfile"
  let mut rest := args
  if let "-f" :: tail := args then
    let path :: more := tail | throw "missing specification file"
    file := path
    rest := more
  let mut flags := #[]
  repeat
    let arg :: tail := rest | break
    if arg == "--" then
      rest := tail
      break
    if !arg.startsWith "-" then break
    unless ["-e", "-u", "-eu", "-ue"].contains arg do
      throw "unsupported shell option"
    flags := flags.push arg
    rest := tail
  return ⟨file, flags, rest⟩

private def mimArguments (opts : MimOptions) (bytes : ByteArray) : Except String (Array String) := do
  let some spec := String.fromUTF8? bytes
    | throw "invalid specification encoding"
  if spec.contains '\x00' then throw "NUL in specification"
  let (target, script) ← mimRecipe spec opts.operands.head?
  -- Keep target and parameters out of shell source, including for unknown names.
  return opts.flags ++ #["-c", script, "sh", target] ++ (opts.operands.drop 1).toArray

private def mimRun (args : List String) : IO UInt32 := do
  let opts ← IO.ofExcept (mimOptions args)
  let bytes ← IO.FS.readBinFile opts.file
  let argv ← IO.ofExcept (mimArguments opts bytes)
  let child ← IO.Process.spawn {cmd := "/bin/sh", args := argv, stdin := .null}
  child.wait

def runMim : Applet := fun prog args =>
  TextApplet.run "mim [-f FILE] [-eu] [TARGET [ARG]...]" (fun _ => mimRun args) prog (args.take 1)

abbrev MimApplet := AppletTag "mim" runMim

end Lutils
