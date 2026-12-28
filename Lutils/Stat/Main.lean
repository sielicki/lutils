-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Filesystem
import Lutils.Stat.Format

namespace Lutils

private def statEscapes (fmt : String) : String := Id.run do
  let mut out := ""
  let mut escape := false
  for c in fmt.toList do
    if escape then
      escape := false
      out := out.push (match c with
        | 'n' => '\n' | 'r' => '\r' | 't' => '\t' | '0' => '\x00'
        | 'a' => '\x07' | 'b' => '\x08' | 'f' => '\x0c' | 'v' => '\x0b'
        | _ => c)
    else if c == '\\' then escape := true
    else out := out.push c
  return if escape then out.push '\\' else out

/-- Following links keeps the operand spelling for both %n and %N.
The default uses lstat even for dangling symlinks. -/
def runStat : Applet := fun prog args => do
  let usage := "stat [-L|--dereference] [-c FORMAT|--format=FORMAT|--printf=FORMAT] [--] FILE..."
  if let some code ← handleMetaFlags prog usage args then return code
  let mut fmt := "  File: %n\n  Size: %s\tLinks: %h\t%F"
  let mut followLinks := false
  let mut needFormat := false
  let mut printfMode := false
  let mut parseOptions := true
  let mut filesRev : List String := []
  for arg in args do
    if needFormat then
      fmt := arg
      needFormat := false
    else if parseOptions && arg == "--" then
      parseOptions := false
    else if parseOptions && (arg == "-L" || arg == "--dereference") then
      followLinks := true
    else if parseOptions && (arg.startsWith "--printf=" || arg.startsWith "--format=") then
      printfMode := arg.startsWith "--printf="
      fmt := (arg.drop (if printfMode then "--printf=" else "--format=").length).copy
    else if parseOptions && ["-c", "-Lc", "--format", "--printf"].contains arg then
      printfMode := arg == "--printf"
      if arg == "-Lc" then followLinks := true
      needFormat := true
    else if parseOptions && (arg.startsWith "-c" || arg.startsWith "-Lc") then
      printfMode := false
      let dereference := arg.startsWith "-Lc"
      if dereference then followLinks := true
      fmt := (arg.drop (if dereference then "-Lc" else "-c").length).copy
    else if parseOptions && arg.startsWith "-" then
      reportError prog s!"unsupported option '{arg}'"
      return exitFail
    else
      filesRev := arg :: filesRev
  if needFormat then
    reportError prog "option '-c' requires a format"
    return exitFail
  let files := filesRev.reverse
  if files.isEmpty then
    reportError prog "expected file operands"
    return exitFail
  let parsed := Stat.parseFormat (if printfMode then statEscapes fmt else fmt)
  let quoted := parsed.toOption.any (·.contains (.field 'N'))
  let unicode ← if quoted then unicodeLocale else pure false
  let mut status := exitOk
  for file in files do
    try
      let snapshot ← FileStat.snapshot file followLinks
      let parts ← IO.ofExcept parsed
      let mut target := none
      if quoted && FileStat.typeBits snapshot.info.mode == FileStat.symlinkType then
        let some link := String.fromUTF8? (← Filesystem.readLinkBytes file)
          | throw (IO.userError "expected UTF-8 link target")
        target := some link
      let text ← IO.ofExcept (Stat.render parts file snapshot target unicode)
      if printfMode then putStr text else IO.println text
    catch e =>
      reportFileError prog file e
      status := exitFail
  return status

/-- Standalone entry point for `stat`. -/
abbrev StatApplet := AppletTag "stat" runStat

end Lutils
