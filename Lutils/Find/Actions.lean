-- SPDX-License-Identifier: Apache-2.0
import Lutils.Find.Predicates

namespace Lutils.Find

open System (FilePath)

private def directive (e : Entry) (c : Char) : IO String := do
  let name := e.path.toString
  match c with
  | '%' => return "%"
  | 'p' => return name
  | 'P' => return ((name.drop e.root.length).dropWhile '/').copy
  | 'H' => return e.root
  | 'f' => return baseNameOf name
  | 'h' => return (e.path.parent.getD ".").toString
  | 's' => return toString e.md.byteSize
  | 'n' => return toString e.md.numLinks
  | 'd' => return toString e.depth
  | 'T' =>
    let ns := toString e.md.modified.nsec
    return toString e.md.modified.sec ++ "." ++ String.ofList (List.replicate (9 - ns.length) '0') ++ ns ++ "0"
  | _ => e.field c

/-- Validate the format before visiting any paths or starting a child. -/
def formatTest (fmt : String) : IO Test := do
  let mut parts : Array (String × Char) := #[]
  let mut literal := ""
  let mut rest := fmt.toList
  while !rest.isEmpty do
    match rest with
    | '%' :: 'T' :: '@' :: more =>
      parts := parts.push (literal, 'T')
      literal := ""
      rest := more
    | '%' :: c :: more =>
      unless "%pPHfhsndiDm".toList.contains c do
        throw (IO.userError s!"unsupported find format %{c}")
      parts := parts.push (literal, c)
      literal := ""
      rest := more
    | '\\' :: c :: more =>
      let value ← match c with
        | '0' => pure '\x00'
        | 'n' => pure '\n'
        | 'r' => pure '\r'
        | 't' => pure '\t'
        | '\\' => pure '\\'
        | _ => throw (IO.userError "unsupported escape in find format")
      literal := literal.push value
      rest := more
    | ['%'] | ['\\'] => throw (IO.userError "incomplete find format")
    | c :: more =>
      literal := literal.push c
      rest := more
    | [] => break
  return fun e => do
    let mut output := ""
    for (s, c) in parts do
      output := output ++ s ++ (← directive e c)
    putStr (output ++ literal)
    return true

def printTest (term : String) : Test := fun e => do
  putStr (e.path.toString ++ term)
  return true

@[extern "lu_find_listing"] private opaque listingFields (path : @& String)
    (follow : Bool) : IO (Array String)
@[extern "lu_readlink"] private opaque listingTarget (path : @& String) : IO ByteArray

private def listingName (bytes : ByteArray) : String := Id.run do
  let mut out := ""
  for b in bytes do
    let c := Char.ofNat b.toNat
    match c with
    | ' ' | '\\' | '"' => out := (out.push '\\').push c
    | '\n' => out := out ++ "\\n"
    | '\r' => out := out ++ "\\r"
    | '\t' => out := out ++ "\\t"
    | '\x08' => out := out ++ "\\b"
    | '\x0c' => out := out ++ "\\f"
    | _ =>
      if b < 32 || b >= 127 then
        let n := b.toNat
        out := out ++ s!"\\{n / 64}{n / 8 % 8}{n % 8}"
      else out := out.push c
  return out

/-- GNU find widens columns as larger numbers or longer names appear.
Keep the display widths local to one expression. -/
def listingTest : IO Test := do
  let widths ← IO.mkRef #[9, 6, 0, 3, 8, 8, 8, 0]
  return fun e => do
    let name := e.path.toString
    let fields ← listingFields name (e.follow && e.md.type != .symlink)
    let mut sizes ← widths.get
    let mut out := ""
    for h : i in [:fields.size] do
      let value := fields[i]
      let width := max sizes[i]! value.length
      sizes := sizes.set! i width
      let spaces := String.ofList (List.replicate (width - value.length) ' ')
      if i == 4 || i == 5 then out := out ++ value ++ spaces
      else out := out ++ spaces ++ value
      out := out.push ' '
    widths.set sizes
    out := out ++ listingName name.toUTF8
    if e.md.type == .symlink then
      out := out ++ " -> " ++ listingName (← listingTarget name)
    putStr (out ++ "\n")
    return true

def deleteTest : Test := fun e => do
  let name := stripTrailingSlashes e.path.toString
  if name == "." then return true
  if (← e.path.symlinkMetadata).type == .dir then IO.FS.removeDir e.path
  else IO.FS.removeFile e.path
  return true

private def launch (argv : List String) (cwd : Option FilePath) : IO Bool := do
  let cmd :: args := argv | throw (IO.userError "missing command")
  let child ← IO.Process.spawn { cmd, args := args.toArray, cwd }
  return (← child.wait) == 0

private def commandPath (localDir : Bool) (e : Entry) : Option FilePath × String :=
  if localDir then (some (e.path.parent.getD "."), "./" ++ baseNameOf e.path.toString)
  else (none, e.path.toString)

private structure Batch where
  cwd : Option FilePath := none
  paths : List String := []
  size : Nat := 0

/-- Each -exec ... {} + has its own queue. A failed child changes the final
find status, unlike the semicolon form where the status is a predicate. -/
private def batched (argv : List String) (localDir : Bool) (failed : IO.Ref Bool)
    (pending : IO.Ref (List (IO Unit))) : IO Test := do
  let queue ← IO.mkRef ({} : Batch)
  let flush : IO Unit := do
    let batch ← queue.get
    unless batch.paths.isEmpty do
      queue.set {}
      unless ← launch (argv ++ batch.paths.reverse) batch.cwd do failed.set true
  pending.modify (flush :: ·)
  return fun e => do
    let (cwd, path) := commandPath localDir e
    let cost := path.utf8ByteSize + 9
    let batch ← queue.get
    if cwd != batch.cwd || batch.size + cost > 65536 then flush
    queue.modify fun b => { cwd, paths := path :: b.paths, size := b.size + cost }
    return true

private inductive ExecCommand where
  | single (argv : List String)
  | batch (argv : List String)
  deriving BEq

private def parseExec (args : List String) : Except String (ExecCommand × List String) :=
  go [] args
where
  go (rev : List String) : List String → Except String (ExecCommand × List String)
    | [] => .error "unterminated -exec"
    | arg :: rest =>
      match arg, rest with
      | ";", more =>
        if rev.isEmpty then .error "missing command"
        else .ok (.single rev.reverse, more)
      | "{}", "+" :: more =>
        if rev.isEmpty || rev.any (·.contains "{}") then
          .error "expected one {} at the end of -exec … +"
        else .ok (.batch rev.reverse, more)
      | _, _ => go (arg :: rev) rest

/-- Splitting off a command and its terminator preserves every argument in order,
including the remainder of the find expression. -/
private theorem parseExec_split (args rev rest : List String) (cmd : ExecCommand)
    (h : parseExec.go rev args = .ok (cmd, rest)) :
    rev.reverse ++ args = match (generalizing := false) cmd with
      | .single argv => argv ++ (";" :: rest)
      | .batch argv => argv ++ ("{}" :: "+" :: rest) := by
  induction args generalizing rev with
  | nil => cases h
  | cons arg args ih =>
    rw [parseExec.go.eq_def] at h
    dsimp only at h
    split at h
    · subst_vars
      split at h <;> cases h <;> rfl
    · subst_vars
      split at h <;> cases h <;> rfl
    · simpa using ih (arg :: rev) h

#guard (parseExec ["echo", "+", "x{}y", "{}", ";", "-print"]).toOption ==
  some (.single ["echo", "+", "x{}y", "{}"], ["-print"])
#guard (parseExec ["rm", "--", "{}", "+", "-o", "-true"]).toOption ==
  some (.batch ["rm", "--"], ["-o", "-true"])
#guard (parseExec ["echo", "x{}y", "{}", "+"]).toOption.isNone
#guard (parseExec ["{}", "+"]).toOption.isNone
#guard (parseExec [";"]).toOption.isNone
#guard (parseExec ["echo", "{}"]).toOption.isNone

def execTest (args : List String) (localDir : Bool) (failed : IO.Ref Bool)
    (pending : IO.Ref (List (IO Unit))) : IO (Test × List String) := do
  if localDir then
    let path := (← IO.getEnv "PATH").getD ""
    if (path.splitOn ":").any (fun dir => !dir.startsWith "/") then
      throw (IO.userError "-execdir requires absolute PATH entries")
    if (args.headD "").contains "{}" then
      throw (IO.userError "-execdir does not allow {} in the command name")
  let (cmd, rest) ← IO.ofExcept (parseExec args)
  match cmd with
  | .single argv =>
    let action : Test := fun e => do
      let (cwd, path) := commandPath localDir e
      launch (argv.map fun arg => arg.replace "{}" path) cwd
    return (action, rest)
  | .batch argv => return (← batched argv localDir failed pending, rest)

end Lutils.Find
