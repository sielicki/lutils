-- SPDX-License-Identifier: Apache-2.0
/- Realpath utility implementation. -/
import Lutils.Shared.Path

namespace Lutils

/-- The head is the current directory. At root, `..` leaves the stack empty. -/
private def lexicalStep (stack : List String) (part : String) : List String :=
  if part = ".." then stack.tail
  else if part = "." ∨ part = "" ∨ part = "/" then stack
  else part :: stack

private def absoluteParts (cwd : System.FilePath) (path : String) : List String :=
  let abs : System.FilePath := if path.startsWith "/" then path else cwd / path
  abs.components

private def stackPath (parts : List String) : String :=
  "/" ++ "/".intercalate parts.reverse

private def lexicalPath (cwd : System.FilePath) (path : String) : String :=
  stackPath ((absoluteParts cwd path).foldl lexicalStep [])

/-- Resolve `realpath -s` against the working directory without following links. -/
def absolutiseLexical (path : String) : IO String := do
  return lexicalPath (← IO.Process.getCurrentDir) path

#guard lexicalPath "/work/tree" ".././lib//file" == "/work/lib/file"
#guard lexicalPath "/work/tree" "/a/../../.." == "/"

private inductive RealpathMode where
  | existing
  | missingLeaf
  | missing

private inductive RealpathLinks where
  | physical
  | logical
  | lexical

/-- Keep the prefixes removed by `..` so logical resolution can check them in
order. The saved stacks share their tails until a check needs the path. -/
private def logicalPlan (parts : List String) (stack : List String := [])
    (checks : List (List String) := []) : String × List (List String) :=
  match parts with
  | [] => (stackPath stack, checks.reverse)
  | part :: rest =>
    logicalPlan rest (lexicalStep stack part) (if part == ".." then stack :: checks else checks)

private theorem logicalPlan_path (parts stack : List String) (checks : List (List String)) :
    (logicalPlan parts stack checks).1 = stackPath (parts.foldl lexicalStep stack) := by
  induction parts generalizing stack checks with
  | nil => rfl
  | cons part rest ih => rw [logicalPlan, List.foldl_cons, ih]

#guard logicalPlan ["tree", "link", "..", "other", "..", "file"] ==
  ("/tree/file", [["link", "tree"], ["other", "tree"]])

private def logicalPath (path : String) (mode : RealpathMode) : IO String := do
  if let .missing := mode then return ← absolutiseLexical path
  let (normalized, checks) := logicalPlan (absoluteParts (← IO.Process.getCurrentDir) path)
  for parts in checks do
    let dir : System.FilePath := stackPath parts
    discard (dir / ".").metadata
  -- A final dot still requires a directory, even when a missing leaf is allowed.
  if (stripTrailingSlashes path).endsWith "/." then return normalized ++ "/."
  return if path.endsWith "/" then normalized ++ "/" else normalized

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

private def resolvePath (path : String) (mode : RealpathMode) (links : RealpathLinks) : IO String := do
  if path.isEmpty then throw (IO.userError "No such file or directory")
  if let .lexical := links then
    let normalized ← absolutiseLexical path
    let file : System.FilePath := normalized
    match mode with
    | .existing => discard file.symlinkMetadata
    | .missingLeaf =>
        let parent ← (file.parent.getD "/").metadata
        if parent.type != .dir then throw (IO.userError "Not a directory")
    | .missing => pure ()
    return normalized
  let path ← if let .logical := links then logicalPath path mode else pure path
  match mode with
  | .existing => toString <$> IO.FS.realPath path
  | .missingLeaf => toString <$> resolveMissingLeaf (stripTrailingSlashes path)
  | .missing => toString <$> prospectiveRealPath path

private def pathParts (path : String) : List String :=
  (path.splitOn "/").filter (!·.isEmpty)

private def viaParentDirs (src dst : List String) : List String :=
  List.replicate src.length ".." ++ dst

private def relativeParts : List String → List String → List String
  | [], dst => dst
  | x :: xs, [] => viaParentDirs (x :: xs) []
  | x :: xs, y :: ys =>
    if x = y then relativeParts xs ys else viaParentDirs (x :: xs) (y :: ys)

private theorem viaParentDirs_resolve (src dst stack : List String) :
    (viaParentDirs src dst).foldl lexicalStep (src.reverse ++ stack) =
      dst.foldl lexicalStep stack := by
  have climb (rev : List String) :
      (viaParentDirs rev dst).foldl lexicalStep (rev ++ stack) =
        dst.foldl lexicalStep stack := by
    induction rev with
    | nil => rfl
    | cons _ _ ih =>
      simp only [viaParentDirs, List.length_cons, List.replicate_succ, List.cons_append,
        List.foldl_cons]
      exact ih
  simpa only [viaParentDirs, List.length_reverse] using climb src.reverse

/-- Following the relative components from the source reaches the same place
as following the canonical destination from the shared parent. -/
private theorem relativeParts_resolve (src dst stack : List String)
    (normal : ∀ p ∈ dst, p ≠ ".." ∧ p ≠ "." ∧ p ≠ "" ∧ p ≠ "/") :
    (relativeParts src dst).foldl lexicalStep (src.reverse ++ stack) =
      dst.foldl lexicalStep stack := by
  induction src generalizing dst stack with
  | nil => rfl
  | cons x xs ih =>
    cases dst with
    | nil => rw [relativeParts, viaParentDirs_resolve]
    | cons y ys =>
      rw [relativeParts]
      split
      · subst x
        obtain ⟨up, here, empty, root⟩ := normal y (by simp)
        have step : lexicalStep stack y = y :: stack := by
          simp [lexicalStep, up, here, empty, root]
        rw [List.reverse_cons, List.append_assoc, List.foldl_cons, step]
        exact ih ys (y :: stack) fun p hp => normal p (by simp [hp])
      · exact viaParentDirs_resolve _ _ _

/-- Both inputs must be canonical absolute paths. Compare whole components. -/
def relativePathFrom (base path : String) : String :=
  let parts := relativeParts (pathParts base) (pathParts path)
  if parts.isEmpty then "." else "/".intercalate parts

theorem relativePathFrom_self (path : String) : relativePathFrom path path = "." := by
  have self (parts : List String) : relativeParts parts parts = [] := by
    induction parts with
    | nil => rfl
    | cons _ _ ih => simp [relativeParts, ih]
  simp [relativePathFrom, self]

#guard relativePathFrom "/dir/sub" "/dir/subset/file" == "../subset/file"
#guard relativePathFrom "/dir/sub" "/" == "../.."
#guard relativePathFrom "/" "/dir/sub" == "dir/sub"

private def withinBase (base path : String) : Bool :=
  base == "/" || base == path || path.startsWith (base ++ "/")

/-- Print canonical paths, optionally relative to another resolved directory. -/
def runRealpath : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "realpath [OPTION]... FILE..." args then
    return code
  let (before, positional) := splitDoubleDash args
  let mut mode := RealpathMode.missingLeaf
  let mut links := RealpathLinks.physical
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
        | 'L' => links := .logical
        | 'P' => links := .physical
        | 's' => links := .lexical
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
    else if a == "--logical" then
      links := .logical
    else if a == "--physical" then
      links := .physical
    else if a == "--no-symlinks" then
      links := .lexical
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
    if let some raw := relativeBase then base ← resolvePath raw mode links
    if let some raw := relativeTo <|> relativeBase then
      let dir ← resolvePath raw mode links
      if withinBase base dir then origin := some dir
  catch e =>
    reportError prog (describeError e)
    return exitFail
  let mut status := exitOk
  for path in paths do
    try
      let resolved ← resolvePath path mode links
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
