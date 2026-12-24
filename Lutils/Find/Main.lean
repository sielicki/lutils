import Lutils.Shared.Walk
import Lutils.Shared.Path

namespace Lutils

private def matchesName (pattern name : String) : Bool :=
  match pattern.splitOn "*" with
  | [exact] => name == exact
  | [left, right] =>
      name.startsWith left && name.endsWith right && name.length >= left.length + right.length
  | _ => false

/-- Descend without evaluating predicates until the minimum depth is reached. -/
private def walkFromDepth (path : System.FilePath)
    (visit : System.FilePath → IO.FS.Metadata → IO Unit)
    (minDepth : Nat) (maxDepth : Option Nat) : IO Unit := do
  match minDepth with
  | 0 => walkEntries path visit maxDepth
  | n + 1 =>
      let md ← path.symlinkMetadata
      if md.type != .dir || maxDepth == some 0 then return
      for entry in ← path.readDir do
        walkFromDepth entry.path visit n (maxDepth.map Nat.pred)

/-- `find [PATH] [-mindepth N] [-maxdepth N] [-name PATTERN] [-type f|d|l] [-empty] [-print|-print0]`.
The starting path is at depth zero. Both depth limits are inclusive. -/
def runFind : Applet := fun prog args => do
  let usage := "find [PATH] [-mindepth N] [-maxdepth N] [-name PATTERN] [-type f|d|l] [-empty] [-print|-print0]"
  if let some code ← handleMetaFlags prog usage args then return code
  let mut rest := args
  let mut root := "."
  if let first :: more := rest then
    if !first.startsWith "-" then
      root := first
      rest := more
  let mut minDepth := 0
  let mut maxDepth := none
  let mut pattern := "*"
  let mut kind : Option IO.FS.FileType := none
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
          pattern := value
          rest := more
      | "-type" :: value :: more =>
          kind ← match value with
            | "f" => pure (some .file)
            | "d" => pure (some .dir)
            | "l" => pure (some .symlink)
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
      if !matchesName pattern (baseNameOf path.toString) then return ()
      if let some select := kind then
        if md.type != select then return ()
      if checkEmpty then
        if md.type == .dir then
          unless (← path.readDir).isEmpty do return ()
        else unless md.type == .file && md.byteSize == 0 do return ()
      putStr (path.toString ++ term)
    walkFromDepth root visit minDepth maxDepth
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `find`. -/
abbrev FindApplet := AppletTag "find" runFind

end Lutils
