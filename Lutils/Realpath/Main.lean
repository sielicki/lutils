-- SPDX-License-Identifier: Apache-2.0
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

private def pathParts (path : String) : List String :=
  (path.splitOn "/").filter (!·.isEmpty)

/-- Both inputs must be canonical absolute paths. Compare whole components. -/
def relativePathFrom (base path : String) : String := Id.run do
  let mut src := pathParts base
  let mut dst := pathParts path
  while !src.isEmpty && src.head? == dst.head? do
    src := src.drop 1
    dst := dst.drop 1
  let parts := List.replicate src.length ".." ++ dst
  return if parts.isEmpty then "." else "/".intercalate parts

private def withinBase (base path : String) : Bool :=
  base == "/" || base == path || path.startsWith (base ++ "/")

/-- Print canonical paths, optionally relative to another resolved directory. -/
def runRealpath : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "realpath [OPTION]... FILE..." args then
    return code
  let (before, positional) := splitDoubleDash args
  let mut mode := RealpathMode.missingLeaf
  let mut lexical := false
  let mut zero := false
  let mut pathsRev : List String := []
  let mut relativeTo : Option String := none
  let mut relativeBase : Option String := none
  let mut pending := ""
  for a in before do
    if !pending.isEmpty then
      if pending == "--relative-to" then relativeTo := some a else relativeBase := some a
      pending := ""
    else if a == "--relative-to" || a == "--relative-base" then pending := a
    else if a.startsWith "--relative-to=" then relativeTo := some (a.drop 14).copy
    else if a.startsWith "--relative-base=" then relativeBase := some (a.drop 16).copy
    else if a.startsWith "-" && !a.startsWith "--" && a.length > 1 then
      for flag in a.toList.drop 1 do
        match flag with
        | 'm' => mode := .missing
        | 'e' => mode := .existing
        | 's' => lexical := true
        | 'z' => zero := true
        | _ =>
            reportError prog s!"invalid option -- '{flag}'"
            return exitFail
    else if a == "--canonicalize-missing" then
      mode := .missing
    else if a == "--canonicalize-existing" then
      mode := .existing
    else if a == "--zero" then
      zero := true
    else if a == "--no-symlinks" then
      lexical := true
    else if a.startsWith "-" && a.length > 1 then
      reportError prog s!"invalid option -- '{a}'"
      return exitFail
    else
      pathsRev := a :: pathsRev
  if !pending.isEmpty then
    reportError prog s!"missing argument for {pending}"
    return exitFail
  let paths := pathsRev.reverse ++ positional
  if paths.isEmpty then
    reportError prog "missing operand"
    IO.eprintln s!"Usage: realpath [OPTION]... FILE..."
    return exitFail
  let term := if zero then "\x00" else "\n"
  let mut base := "/"
  let mut origin : Option String := none
  try
    if let some raw := relativeBase then base ← resolvePath raw mode lexical
    if let some raw := relativeTo <|> relativeBase then
      let dir ← resolvePath raw mode lexical
      if withinBase base dir then origin := some dir
  catch e =>
    reportError prog (describeError e)
    return exitFail
  let mut status := exitOk
  for path in paths do
    try
      let resolved ← resolvePath path mode lexical
      let result := match origin with
        | some dir => if withinBase base resolved then relativePathFrom dir resolved else resolved
        | none => resolved
      putStr (result ++ term)
    catch e =>
      reportFileError prog path e
      status := exitFail
  return status

/-- Standalone entry point for `realpath`. -/
abbrev RealpathApplet := AppletTag "realpath" runRealpath

end Lutils
