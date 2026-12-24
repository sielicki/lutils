/- Realpath utility implementation. -/
import Lutils.Shared.Path

namespace Lutils

/-- Lexical absolutisation used by `realpath -s`: absolutise against the
working directory and normalise `.`/`..` textually. -/
def absolutiseLexical (path : String) : IO String := do
  let cwd ← IO.Process.getCurrentDir
  let abs : System.FilePath :=
    if path.startsWith "/" then path
    else cwd / path
  let mut reversedParts : List String := []
  for part in abs.components do
    if part == "." || part.isEmpty then
      continue
    else if part == ".." then
      reversedParts := reversedParts.drop 1
    else if part == "/" then
      continue
    else
      reversedParts := part :: reversedParts
  return "/" ++ "/".intercalate reversedParts.reverse

private inductive RealpathMode where
  | existing
  | missingLeaf
  | missing

/-- By default only the final component may be missing. Resolve its parent
physically, preserving the normal checks for inaccessible paths and non-directories. -/
private def resolveMissingLeaf (path : System.FilePath) : IO System.FilePath := do
  match ← path.symlinkMetadata.toBaseIO with
  | .ok _ => IO.FS.realPath path
  | .error err =>
      let .noFileOrDirectory .. := err | throw err
      let some leaf := path.fileName | throw err
      let parent := path.parent.getD "."
      let dir ← IO.FS.realPath parent
      unless ← dir.isDir do throw err
      return dir / leaf

private def resolvePath (path : String) (mode : RealpathMode) (lexical : Bool) : IO String := do
  if path.isEmpty then throw (IO.userError "No such file or directory")
  if lexical then
    let normalized ← absolutiseLexical path
    let file : System.FilePath := normalized
    match mode with
    | .existing => discard file.symlinkMetadata
    | .missingLeaf =>
        let parent ← (file.parent.getD "/").metadata
        if parent.type != .dir then throw (IO.userError "Not a directory")
    | .missing => pure ()
    return normalized
  match mode with
  | .existing => toString <$> IO.FS.realPath path
  | .missingLeaf => toString <$> resolveMissingLeaf (stripTrailingSlashes path)
  | .missing => toString <$> prospectiveRealPath path

/-- `realpath [-e|-m] [-s] [-z] PATH...`: print canonical paths. -/
def runRealpath : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "realpath [OPTION]... FILE..." args then
    return code
  let (before, positional) := splitDoubleDash args
  let mut mode := RealpathMode.missingLeaf
  let mut lexical := false
  let mut zero := false
  let mut pathsRev : List String := []
  for a in before do
    if a == "-m" || a == "--canonicalize-missing" then
      mode := .missing
    else if a == "-e" || a == "--canonicalize-existing" then
      mode := .existing
    else if a == "-z" || a == "--zero" then
      zero := true
    else if a == "-s" || a == "--no-symlinks" then
      lexical := true
    else if a.startsWith "-" && a.length > 1 then
      reportError prog s!"invalid option -- '{a}'"
      return exitFail
    else
      pathsRev := a :: pathsRev
  let paths := pathsRev.reverse ++ positional
  if paths.isEmpty then
    reportError prog "missing operand"
    IO.eprintln s!"Usage: realpath [OPTION]... FILE..."
    return exitFail
  let term := if zero then "\x00" else "\n"
  let mut status := exitOk
  for path in paths do
    try
      let resolved ← resolvePath path mode lexical
      putStr (resolved ++ term)
    catch e =>
      reportFileError prog path e
      status := exitFail
  return status

/-- Multicall registration for `realpath`. -/
abbrev RealpathApplet := AppletTag "realpath" runRealpath

end Lutils
