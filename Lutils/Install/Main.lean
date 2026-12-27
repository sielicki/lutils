-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Destination
import Lutils.Shared.Mode
import Lutils.Shared.Posix
import Lutils.Shared.TextApplet

namespace Lutils

open System (FilePath)

@[extern "lu_install_new"] private opaque copyInstallNew (src dest : @& String)
    (mode : UInt32) (timestampsFrom : @& String) : IO Unit
@[extern "lu_mkdir_mode"] private opaque installDirMode (path : @& String)
    (mode : UInt32) (parents : Bool) : IO Unit

/-- Split short flags until a value-taking option consumes the rest, e.g. -Dpm644. -/
private def installArgs (args : List String) : Except String TextApplet.Args := do
  let mut words := #[]
  let mut literal := false
  let mut value := false
  for arg in args do
    if literal || value then
      words := words.push arg
      value := false
    else if arg.startsWith "--" || !arg.startsWith "-" || arg == "-" then
      words := words.push arg
      literal := arg == "--"
      value := arg == "--mode" || arg == "--target-directory" || arg == "--strip-program"
    else
      let (flags, rest) := arg.toList.tail.span (fun c => c != 'm' && c != 't')
      for c in flags do words := words.push ("-" ++ String.singleton c)
      if !rest.isEmpty then
        words := words.push ("-" ++ String.ofList rest)
        value := rest.length == 1
  TextApplet.parseArgs words.toList
    ["-d", "--directory", "-D", "-T", "--no-target-directory", "-p",
     "--preserve-timestamps", "-v", "--verbose", "-c", "-s", "--strip"]
    ["-m", "--mode", "-t", "--target-directory", "--strip-program"]

private def installDirectory (path : FilePath) (mode : UInt32) (verbose : Bool) : IO Unit := do
  let dir : FilePath := stripTrailingSlashes path.toString
  if let some parent := dir.parent then IO.FS.createDirAll parent
  if ← dir.isDir then
    if (← dir.symlinkMetadata).type == .symlink then
      throw (IO.userError "refusing to change mode through a symlink")
    Posix.setMode dir.toString mode
  else
    installDirMode dir.toString mode false
    if verbose then IO.println s!"install: creating directory '{dir}'"

private def installOne (prog : String) (mode : UInt32) (preserve verbose : Bool)
    (strip : Option String) (src path : FilePath) : IO UInt32 := do
  try
    let times := if preserve then src.toString else ""
    if let some cmd := strip then
      -- Strip privately. The final copy retains the exclusive-create and
      -- restrictive initial mode even if strip rewrites its input by rename.
      IO.FS.withTempDir fun dir => do
        let staged := dir / "object"
        copyInstallNew src.toString staged.toString 0o600 ""
        let child ← IO.Process.spawn { cmd, args := #[staged.toString] }
        if (← child.wait) != 0 then throw (IO.userError "strip failed")
        copyInstallNew staged.toString path.toString mode times
    else copyInstallNew src.toString path.toString mode times
    if verbose then IO.println s!"'{src}' -> '{path}'"
    return exitOk
  catch e =>
    reportFileError prog path.toString e
    return exitFail

def runInstall : Applet := fun prog args => do
  let usage := "install [-DpsT] [-t DIR] [-m MODE] SOURCE... DEST | install -d [-m MODE] DIR..."
  if let some code ← handleMetaFlags prog usage args then return code
  try
    let opts ← IO.ofExcept (installArgs args)
    let dirs := opts.has "-d" || opts.has "--directory"
    let preserve := opts.has "-p" || opts.has "--preserve-timestamps"
    let verbose := opts.has "-v" || opts.has "--verbose"
    let strip := if opts.has "-s" || opts.has "--strip" then
      some (opts.get "--strip-program" "strip") else none
    let exact := opts.has "-T" || opts.has "--no-target-directory"
    let mut target : Option String := none
    let mut raw := "755"
    for (key, val) in opts.options.reverse do
      if key == "--strip-program" then continue
      if key == "-m" || key == "--mode" then
        raw := if val.startsWith "=" && (val.drop 1).copy.toNat?.isSome then (val.drop 1).copy else val
      else
        if target.isSome then throw (IO.userError "multiple target directories")
        target := some val
    let mode := ((← IO.ofExcept (Mode.parse raw)).apply 0 0 dirs).toUInt32
    if opts.operands.isEmpty then throw (IO.userError "missing file operand")
    if dirs then
      if target.isSome || exact || strip.isSome then throw (IO.userError "incompatible directory options")
      for path in opts.operands do installDirectory path mode verbose
      return exitOk
    if exact && target.isSome then throw (IO.userError "incompatible target options")
    if opts.has "-D" then
      if let some dir := target then IO.FS.createDirAll dir
      else if opts.operands.length == 2 then
        let dest : FilePath := opts.operands.getLast?.getD ""
        if let some parent := dest.parent then IO.FS.createDirAll parent
    let dest : DestinationArgs := ⟨[], opts.operands, target, exact⟩
    dest.forSources prog (installOne prog mode preserve verbose strip)
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `install`. -/
abbrev InstallApplet := AppletTag "install" runInstall

end Lutils
