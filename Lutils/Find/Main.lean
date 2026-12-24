import Lutils.Shared.Walk
import Lutils.Shared.Path

namespace Lutils

private def matchesName (pattern name : String) : Bool :=
  match pattern.splitOn "*" with
  | [exact] => name == exact
  | [left, right] =>
      name.startsWith left && name.endsWith right && name.length >= left.length + right.length
  | _ => false

/-- Under -L, dangling links are still selectable with -type l. -/
private def targetMetadata (path : System.FilePath) : IO IO.FS.Metadata := do
  match ← path.metadata.toBaseIO with
  | .ok md => return md
  | .error (.noFileOrDirectory ..) | .error (.inappropriateType _ 20 _) => path.symlinkMetadata
  | .error e => throw e

/-- Track only the current branch so sibling links to the same directory
are both searched. Keep the original paths for predicates and output. -/
private partial def walkFromDepth (prog : String) (path : System.FilePath)
    (visit : System.FilePath → IO.FS.Metadata → IO Unit)
    (minDepth : Nat) (maxDepth : Option Nat) (followLinks : Bool)
    (ancestors : List System.FilePath) : IO UInt32 := do
  try
    if !followLinks && minDepth == 0 then
      walkEntries path visit maxDepth
      return exitOk
    let md ← if followLinks then targetMetadata path else path.symlinkMetadata
    let mut stack := ancestors
    if followLinks && md.type == .dir then
      let resolved ← IO.FS.realPath path
      if ancestors.contains resolved then
        reportError prog s!"File system loop detected at '{path}'"
        return exitFail
      stack := resolved :: ancestors
    if minDepth == 0 then visit path md
    if md.type != .dir || maxDepth == some 0 then return exitOk
    let mut status := exitOk
    for entry in ← path.readDir do
      let code ← walkFromDepth prog entry.path visit minDepth.pred (maxDepth.map Nat.pred)
        followLinks stack
      if code != exitOk then status := exitFail
    return status
  catch e =>
    reportFileError prog path.toString e
    return exitFail

/-- `find [-P|-L] [PATH] [-mindepth N] [-maxdepth N] [-name PATTERN] [-type f|d|l] [-empty] [-print|-print0]`.
The starting path is at depth zero. Both depth limits are inclusive.
Repeated name and type tests are combined by implicit AND. -/
def runFind : Applet := fun prog args => do
  let usage := "find [-P|-L] [PATH] [-mindepth N] [-maxdepth N] [-name PATTERN] [-type f|d|l] [-empty] [-print|-print0]"
  if let some code ← handleMetaFlags prog usage args then return code
  let (flags, operands) := args.span (fun arg => arg == "-P" || arg == "-L")
  let followLinks := flags.getLast? == some "-L"
  let mut rest := operands
  let mut root := "."
  if let first :: more := rest then
    if !first.startsWith "-" then
      root := first
      rest := more
  let mut minDepth := 0
  let mut maxDepth := none
  let mut patterns : List String := []
  let mut kinds : List IO.FS.FileType := []
  let mut checkEmpty := false
  let mut term := "\n"
  try
    while !rest.isEmpty do
      match rest with
      | "-mindepth" :: raw :: more =>
          let some n := raw.toNat? | throw (IO.userError "invalid depth")
          minDepth := n
          rest := more
      | "-maxdepth" :: raw :: more =>
          let some n := raw.toNat? | throw (IO.userError "invalid depth")
          maxDepth := some n
          rest := more
      | "-name" :: value :: more =>
          if (value.splitOn "*").length > 2 || value.contains '?' || value.contains '[' then
            throw (IO.userError "only one * wildcard is supported")
          patterns := value :: patterns
          rest := more
      | "-type" :: value :: more =>
          kinds ← match value with
            | "f" => pure (.file :: kinds)
            | "d" => pure (.dir :: kinds)
            | "l" => pure (.symlink :: kinds)
            | _ => throw (IO.userError "expected f, d or l")
          rest := more
      | "-empty" :: more =>
          checkEmpty := true
          rest := more
      | ["-print0"] =>
          term := "\x00"
          break
      | ["-print"] => break
      | _ => throw (IO.userError "unsupported find expression")
    let visit := fun (path : System.FilePath) (md : IO.FS.Metadata) => do
      unless kinds.all (· == md.type) do return ()
      let name := baseNameOf path.toString
      unless patterns.all (fun pattern => matchesName pattern name) do return ()
      if checkEmpty then
        if md.type == .dir then
          unless (← path.readDir).isEmpty do return ()
        else unless md.type == .file && md.byteSize == 0 do return ()
      putStr (path.toString ++ term)
    walkFromDepth prog root visit minDepth maxDepth followLinks []
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `find`. -/
abbrev FindApplet := AppletTag "find" runFind

end Lutils
