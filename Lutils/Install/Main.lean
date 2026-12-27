-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Destination
import Lutils.Shared.Mode
import Lutils.Shared.Posix

namespace Lutils

open System (FilePath)

@[extern "lu_install_new"] private opaque copyInstallNew (src dest : @& String)
    (mode : UInt32) (timestampsFrom : @& String) : IO Unit
@[extern "lu_mkdir_mode"] private opaque installDirMode (path : @& String)
    (mode : UInt32) (parents : Bool) : IO Unit

namespace Install

open scoped TextApplet in
/-- Split short flags until a value-taking option consumes the rest, e.g. -Dpm644. -/
private def parseArgs (args : List String) : Except String TextApplet.Args := do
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
  cli% (words.toList) ["-d", "--directory", "-D", "-T", "--no-target-directory", "-p",
    "--preserve-timestamps", "-v", "--verbose", "-c", "-s", "--strip",
    "-m" : required, "--mode" : required, "-t" : required, "--target-directory" : required,
    "--strip-program" : required]

open scoped Mode in
/-- Options are stored newest first. Parse only the winning mode, including the
`-m=755` spelling, and resolve symbolic permissions against an empty mode. -/
def permissions (options : List (String × String)) (dirs : Bool) : Except String UInt32 := do
  let spec ← match options.find? (fun p => p.1 == "-m" || p.1 == "--mode") with
    | none => pure (mode% "755")
    | some (_, raw) =>
      if raw.startsWith "=" then
        let digits := (raw.drop 1).copy
        Mode.parse (if digits.toNat?.isSome then digits else raw)
      else Mode.parse raw
  return (spec.apply 0 0 dirs).toUInt32

/-- Either mode spelling makes every older option irrelevant to permission selection,
even if the older mode would have failed to parse. -/
theorem permissions_override (newer older : List (String × String)) (key raw : String)
    (dirs : Bool) (h : key = "-m" ∨ key = "--mode") :
    permissions (newer ++ ((key, raw) :: older)) dirs =
      permissions (newer ++ [(key, raw)]) dirs := by
  rcases h with rfl | rfl <;> simp [permissions, List.find?_append]

#guard_proofs permissions_override

private inductive Action where
  | directories (paths : List String)
  | files (dest : DestinationArgs) (createDir : Option FilePath)
      (preserve : Bool) (strip : Option String)

private structure Plan where
  mode : UInt32
  verbose : Bool
  action : Action

private def parse (args : List String) : Except String Plan := do
  let opts ← parseArgs args
  let dirs := opts.has "-d" || opts.has "--directory"
  let verbose := opts.has "-v" || opts.has "--verbose"
  let strip := if opts.has "-s" || opts.has "--strip" then
    some (opts.get "--strip-program" "strip") else none
  let exact := opts.has "-T" || opts.has "--no-target-directory"
  let mut target : Option String := none
  for (key, val) in opts.options do
    if key == "-t" || key == "--target-directory" then
      if target.isSome then throw "multiple target directories"
      target := some val
  let mode ← permissions opts.options dirs
  if opts.operands.isEmpty then throw "missing file operand"
  if dirs then
    if target.isSome || exact || strip.isSome then throw "incompatible directory options"
    return ⟨mode, verbose, .directories opts.operands⟩
  if exact && target.isSome then throw "incompatible target options"
  let createDir : Option FilePath := if !opts.has "-D" then none else
    match target, opts.operands with
    | some dir, _ => some dir
    | none, [_, dst] => (dst : FilePath).parent
    | _, _ => none
  let dest : DestinationArgs := ⟨[], opts.operands, target, exact⟩
  let preserve := opts.has "-p" || opts.has "--preserve-timestamps"
  return ⟨mode, verbose, .files dest createDir preserve strip⟩

#guard (Plan.mode <$> parse ["src", "dst"]) = .ok 0o755
#guard (parse ["-d", "--", "-m888", "--"]).toOption.any fun p =>
  match p.action with
  | .directories paths => p.mode == 0o755 && paths == ["-m888", "--"]
  | _ => false
#guard (parse ["--mode=888", "-Dpm=640", "src", "out/file"]).toOption.any fun p =>
  match p.action with
  | .files _ dir preserve _ => p.mode == 0o640 && dir == some "out" && preserve
  | _ => false
#guard (parse ["-Dstbin", "--strip-program=tool", "--", "-d"]).toOption.any fun p =>
  match p.action with
  | .files dest dir _ strip => dest.files == ["-d"] && dir == some "bin" && strip == some "tool"
  | _ => false
#guard (Plan.mode <$> parse ["-m888", "--mode=a+X", "-d", "out"]) = .ok 0o111
#guard (Plan.mode <$> parse ["-m888", "--mode"]) = .error "missing value for --mode"
#guard (Plan.mode <$> parse ["-m888", "-ta", "--target-directory=b"]) =
  .error "multiple target directories"
#guard (Plan.mode <$> parse ["-m644", "--mode=888"]) = .error "invalid octal mode"
#guard (Plan.mode <$> parse ["-ds"]) = .error "missing file operand"
#guard (Plan.mode <$> parse ["-ds", "out"]) = .error "incompatible directory options"
#guard (Plan.mode <$> parse ["-Ttbin", "src"]) = .error "incompatible target options"

end Install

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
    let plan ← IO.ofExcept (Install.parse args)
    match plan.action with
    | .directories paths =>
      for path in paths do installDirectory path plan.mode plan.verbose
      return exitOk
    | .files dest createDir preserve strip =>
      if let some dir := createDir then IO.FS.createDirAll dir
      dest.forSources prog (installOne prog plan.mode preserve plan.verbose strip)
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `install`. -/
abbrev InstallApplet := AppletTag "install" runInstall

end Lutils
