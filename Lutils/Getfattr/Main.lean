-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

-- The kernel returns a NUL-delimited name list when no name is requested.
@[extern "lu_getfattr"] private opaque readAttributes
    (path : @& String) (name : @& Option String) (noFollow : Bool) : IO ByteArray

private def showAttributes (path : String) (key : Option String) (noFollow : Bool) : IO Unit := do
  let names ← match key with
    | some name => pure [name]
    | none => do
      let data ← readAttributes path none noFollow
      let some text := String.fromUTF8? data | throw (IO.userError "invalid attribute name")
      pure ((text.splitOn "\x00").filter (· != ""))
  if names.isEmpty then return
  IO.println s!"# file: {path}"
  for name in names do
    let value ← readAttributes path (some name) noFollow
    -- BusyBox prints the value as a bounded C string, with no encoding.
    let mut size := 0
    for byte in value do
      if byte == 0 then break
      size := size + 1
    putStr (name ++ "=\"")
    writeStdout (value.extract 0 size)
    IO.println "\""
  IO.println ""

def runGetfattr : Applet :=
  TextApplet.run "getfattr [-h] [-d | -n NAME] FILE..." fun args => do
    let opts ← TextApplet.parse args ["-d", "-h"] ["-n"]
    let key := opts.options.head?.map Prod.snd
    if opts.operands.isEmpty || (opts.has "-d" && key.isSome) then
      throw (IO.userError "expected files and at most one of -d or -n")
    let mut code := exitOk
    for path in opts.operands do
      try showAttributes path key (opts.has "-h")
      catch e =>
        if isBrokenPipe e then throw e
        reportFileError "getfattr" path e
        code := exitFail
    return code

abbrev GetfattrApplet := AppletTag "getfattr" runGetfattr

end Lutils
