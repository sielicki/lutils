-- SPDX-License-Identifier: Apache-2.0
import Lutils.Find.Actions

namespace Lutils.Find

open System (FilePath)

private structure Options where
  minDepth : Nat := 0
  maxDepth : Option Nat := none
  follow : Bool := false
  followRoots : Bool := false
  postorder : Bool := false
  deletes : Bool := false
  prunes : Bool := false
  implicitPrint : Bool := true
  extended : Bool := false
  rootsFile : Option String := none

private structure Plan where
  optimize : Bool
  options : IO.Ref Options
  failed : IO.Ref Bool
  prepare : IO.Ref (List (IO Unit))
  pending : IO.Ref (List (IO Unit))

private def primary (plan : Plan) (op : String) (args : List String) :
    IO (Test × List String) := do
  let opts ← plan.options.get
  if ["-print", "-print0", "-printf", "-fprint", "-fprint0", "-fprintf",
      "-ls", "-delete", "-exec", "-execdir"].contains op then
    plan.options.modify fun o => { o with implicitPrint := false }
  match op with
  | "-print" => return (printTest "\n", args)
  | "-print0" => return (printTest "\x00", args)
  | "-ls" => return (← listingTest, args)
  | "-true" => return (always, args)
  | "-false" => return (fun _ => pure false, args)
  | "-depth" =>
    plan.options.modify fun o => { o with postorder := true }
    return (always, args)
  | "-delete" =>
    plan.options.modify fun o => { o with deletes := true }
    return (deleteTest, args)
  | "-prune" =>
    plan.options.modify fun o => { o with prunes := true }
    let prune : Test := fun e => do
      e.prune.set true
      return true
    return (prune, args)
  | "-empty" => return (emptyTest, args)
  | "-executable" | "-readable" | "-writable" => return (accessTest op, args)
  | "-exec" | "-execdir" => execTest args (op == "-execdir") plan.failed plan.pending
  | _ =>
    let raw :: rest := args | throw (IO.userError s!"invalid or incomplete expression {op}")
    match op with
    | "-files0-from" =>
      if opts.rootsFile.isSome then throw (IO.userError "repeated -files0-from")
      plan.options.modify fun o => { o with rootsFile := some raw }
      return (always, rest)
    | "-mindepth" | "-maxdepth" =>
      let some depth := raw.toNat? | throw (IO.userError "invalid depth")
      if op == "-mindepth" then plan.options.modify fun o => { o with minDepth := depth }
      else plan.options.modify fun o => { o with maxDepth := some depth }
      return (always, rest)
    | "-regextype" =>
      unless ["emacs", "posix-extended", "posix-egrep", "egrep"].contains raw do
        throw (IO.userError "unsupported regex type")
      plan.options.modify fun o => { o with extended := raw != "emacs" }
      return (always, rest)
    | "-name" | "-iname" | "-lname" | "-ilname" | "-path" | "-ipath" | "-wholename" | "-iwholename"
    | "-regex" | "-iregex" => return (← patternTest op raw opts.extended, rest)
    | "-type" | "-xtype" => return (← kindTest raw (op == "-xtype"), rest)
    | "-perm" => return (← permTest raw, rest)
    | "-size" => return (← sizeTest raw, rest)
    | "-newer" => return (← newerTest raw (opts.follow || opts.followRoots), rest)
    | "-samefile" => return (← sameFileTest raw (opts.follow || opts.followRoots), rest)
    | "-newermt" => return (← newerTimeTest raw, rest)
    | "-printf" => return (← formatTest raw, rest)
    | "-fprint" | "-fprint0" =>
      let term := if op == "-fprint" then "\n" else "\x00"
      return (printTest term (← fileWriter raw plan.prepare), rest)
    | "-fprintf" =>
      let fmt :: more := rest | throw (IO.userError "missing -fprintf format")
      return (← formatTest fmt (← fileWriter raw plan.prepare), more)
    | _ => throw (IO.userError s!"unsupported find expression {op}")

private def testOrder : String → Option Nat
  | "-name" | "-iname" | "-path" | "-ipath" | "-wholename" | "-iwholename"
  | "-regex" | "-iregex" => some 0
  | "-type" | "-xtype" => some 1
  | "-size" | "-newer" | "-newermt" | "-perm" | "-samefile" => some 2
  | _ => none

#guard ["-size", "-name", "-type", "-quit", "-exec", "-o"].map testOrder ==
  [some 2, some 0, some 1, none, none, none]

/-- At -O2, compile adjacent tests in argument order, then check names
before types and inode data. An action or a group ends the run. -/
private def conjunction (plan : Plan) (op : String) (args : List String) (precedence : Nat) :
    IO (Test × List String) := do
  let (first, tail) ← primary plan op args
  if !plan.optimize || precedence > 2 then return (first, tail)
  let some rank := testOrder op | return (first, tail)
  let mut tests := [(rank, first)]
  let mut rest := tail
  while !rest.isEmpty do
    let next :: more := (match rest with
      | "-a" :: xs | "-and" :: xs => xs
      | xs => xs) | break
    let some priority := testOrder next | break
    let (test, remaining) ← primary plan next more
    tests := (priority, test) :: tests
    rest := remaining
  let ordered := tests.reverse.mergeSort (fun a b => a.1 ≤ b.1)
  let check : Test := fun e => do
    for (_, test) in ordered do
      unless ← test e do return false
    return true
  return (check, rest)

/-- None stops evaluation, even through negation or a disjunction. -/
private abbrev Expression := Entry → IO (Option Bool)

private def evaluate (test : Test) : Expression := fun e => some <$> test e

/-- Negation binds tighter than conjunction (including adjacency), then disjunction. -/
private partial def expression (plan : Plan) (args : List String) (precedence : Nat) :
    IO (Expression × List String) := do
  let op :: args := args | throw (IO.userError "missing expression")
  let (first, tail) ← match op with
    | "(" => do
      let (inside, more) ← expression plan args 0
      let ")" :: rest := more | throw (IO.userError "missing closing parenthesis")
      pure (inside, rest)
    | "!" | "-not" => do
      let (test, rest) ← expression plan args 3
      let negate : Expression := fun e => do return (← test e).map Bool.not
      pure (negate, rest)
    | "-quit" => pure (((fun _ => pure none) : Expression), args)
    | _ => do
      let (test, rest) ← conjunction plan op args precedence
      pure (evaluate test, rest)
  let mut left := first
  let mut rest := tail
  while !rest.isEmpty do
    let token := rest.headD ""
    if token == ")" then break
    let disjunction := token == "-o" || token == "-or"
    let binding := if disjunction then 1 else 2
    if binding < precedence then break
    if disjunction || token == "-a" || token == "-and" then rest := rest.drop 1
    let (right, more) ← expression plan rest (binding + 1)
    let previous := left
    left := fun e => do
      let some ok ← previous e | return none
      if ok == disjunction then return some ok
      right e
    rest := more
  return (left, rest)

/-- Track only the current branch so sibling links to the same directory
are both searched. Return true on -quit, independently of earlier errors. -/
private partial def walk (prog root : String) (opts : Options) (test : Expression)
    (failed : IO.Ref Bool) (path : FilePath) (depth : Nat) (ancestors : List FilePath) : IO Bool := do
  try
    let follow := opts.follow || (depth == 0 && opts.followRoots)
    let md ← if follow then targetMetadata path else path.symlinkMetadata
    let mut stack := ancestors
    if opts.follow && md.type == .dir then
      let resolved ← IO.FS.realPath path
      if ancestors.contains resolved then
        reportError prog s!"File system loop detected at '{path}'"
        failed.set true
        return false
      stack := resolved :: ancestors
    let prune ← IO.mkRef false
    let entry : Entry := { root, path, md, follow, depth, prune }
    let visit : IO Bool := do
      if depth < opts.minDepth then return false
      let some matched ← test entry | return true
      if matched && opts.implicitPrint then discard (printTest "\n" putStr entry)
      return false
    let after := opts.postorder || opts.deletes
    if !after then
      if ← visit then return true
    if md.type == .dir && opts.maxDepth != some depth && !(← prune.get) then
      for child in ← path.readDir do
        -- FilePath.join inserts a slash even if the supplied root already
        -- ends in one. Preserve the original root for -path, -printf and -exec.
        let next : FilePath := if path.toString.endsWith "/" then
          path.toString ++ child.fileName else child.path
        if ← walk prog root opts test failed next (depth + 1) stack then return true
    if after then visit else return false
  catch e =>
    reportFileError prog path.toString e
    failed.set true
    return false

/-- Visit NUL-delimited starting points incrementally. Stop reading immediately
on -quit and accept a final nonempty name without its delimiter. -/
private def visitRootsFile (prog file : String) (failed : IO.Ref Bool)
    (visit : String → IO Bool) : IO Unit := do
  let readChunk ← operandChunkReader file .eightKiB
  let process : ByteArray → IO Bool := fun bytes => do
    let some name := String.fromUTF8? bytes | throw (IO.userError "expected UTF-8 starting point")
    if name.isEmpty then
      reportError prog "empty starting point in -files0-from"
      failed.set true
      return false
    visit name
  let mut name := ByteArray.empty
  repeat
    let chunk ← readChunk
    if chunk.isEmpty then break
    for byte in chunk do
      if byte == 0 then
        if ← process name then return
        name := ByteArray.empty
      else name := name.push byte
  unless name.isEmpty do discard (process name)

def run : Applet := fun prog args => do
  let usage := "find [-P|-H|-L] [-O2] [PATH...] [EXPRESSION]"
  if let some code ← handleMetaFlags prog usage (args.take 1) then return code
  let (flags, operands) := args.span (fun arg => ["-P", "-H", "-L", "-O2"].contains arg)
  let policy := (flags.filter (· != "-O2")).getLast?
  let follow := policy == some "-L"
  let followRoots := policy == some "-H"
  let (roots, tokens) := operands.span fun s =>
    (!s.startsWith "-" || s == "-") && s != "!" && s != "("
  try
    let plan : Plan := {
      optimize := flags.contains "-O2"
      options := ← IO.mkRef ({ follow, followRoots } : Options)
      failed := ← IO.mkRef false
      prepare := ← IO.mkRef []
      pending := ← IO.mkRef []
    }
    let (test, extra) ← if tokens.isEmpty then pure (evaluate always, []) else expression plan tokens 0
    unless extra.isEmpty do throw (IO.userError "unexpected closing parenthesis")
    let opts ← plan.options.get
    if opts.prunes && opts.deletes && !opts.postorder then
      throw (IO.userError "-delete makes -prune ineffective, use -depth to confirm")
    if opts.rootsFile.isSome && !roots.isEmpty then
      throw (IO.userError "cannot combine paths and -files0-from")
    for prepare in (← plan.prepare.get).reverse do prepare
    let visit := fun root => walk prog root opts test plan.failed root 0 []
    if let some file := opts.rootsFile then
      try visitRootsFile prog file plan.failed visit
      catch e =>
        reportFileError prog file e
        plan.failed.set true
    else
      for root in (if roots.isEmpty then ["."] else roots) do
        if ← visit root then break
    for flush in (← plan.pending.get).reverse do
      try flush
      catch e =>
        reportError prog (describeError e)
        plan.failed.set true
    return if ← plan.failed.get then exitFail else exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

end Lutils.Find

namespace Lutils

def runFind : Applet := Find.run

/-- Standalone entry point for `find`. -/
abbrev FindApplet := AppletTag "find" runFind

end Lutils
