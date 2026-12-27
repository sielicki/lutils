-- SPDX-License-Identifier: Apache-2.0
/- Mkdir utility implementation. -/
import Lutils.Shared.Link
import Lutils.Shared.Path
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_mkdir_mode"] private opaque mkdirMode (path : @& String)
    (mode : UInt32) (parents : Bool) : IO Unit

private def permissionBits (mode : String) : Option UInt32 := do
  guard (!mode.isEmpty)
  let mut bits := 0
  for digit in mode.toList do
    guard (digit >= '0' && digit <= '7')
    bits := bits * 8 + (digit.toNat - '0'.toNat)
    guard (bits <= 0o777)
  return bits.toUInt32

private def mkdirFailure (operand : String) (parents : Bool) (e : IO.Error) :
    IO (String × String) := do
  match e with
  | .alreadyExists (some path) _ _ =>
    -- createDirAll reports the component where it stopped. GNU diagnoses
    -- traversal of a non-directory parent, but keeps EEXIST for dangling links.
    if parents && path != stripTrailingSlashes operand then
      if ← (System.FilePath.mk path).pathExists then
        return (path, "Not a directory")
      return (path, describeError e)
  | .inappropriateType _ _ _ => return (operand, "Not a directory")
  | _ => pure ()
  return (operand, describeError e)

/-- `mkdir [-p] [-m OCTAL] DIRECTORY...` -/
def runMkdir : Applet := fun prog args => do
  let usage := "mkdir [-p] [-m OCTAL] DIRECTORY..."
  if let some code ← handleMetaFlags prog usage args then return code
  let opts ← try
    TextApplet.parse args ["-p", "--parents", "-v", "--verbose"] ["-m", "--mode"]
  catch e =>
    reportError prog (describeError e)
    return exitFail
  let parents := opts.has "-p" || opts.has "--parents"
  let mut mode : Option UInt32 := none
  if let some (_, raw) := opts.options.head? then
    let some bits := permissionBits raw | do
      reportError prog s!"invalid mode {← linkQuote raw}"
      return exitFail
    mode := some bits
  if opts.operands.isEmpty then
    reportError prog "missing operand"
    IO.eprintln s!"Usage: {usage}"
    return exitFail
  let mut status := exitOk
  for d in opts.operands do
    try
      if let some bits := mode then
        if parents then
          -- Only the leaf gets the explicit mode, even with trailing slashes.
          let path : System.FilePath := stripTrailingSlashes d
          if let some parent := path.parent then IO.FS.createDirAll parent
        mkdirMode d bits parents
      else if parents then IO.FS.createDirAll d
      else IO.FS.createDir d
    catch e =>
      let (path, reason) ← mkdirFailure d parents e
      reportError prog s!"cannot create directory {← linkQuote path}: {reason}"
      status := exitFail
  return status

/-- Standalone entry point for `mkdir`. -/
abbrev MkdirApplet := AppletTag "mkdir" runMkdir

end Lutils
