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

private structure Plan where
  options : IO.Ref Options
  failed : IO.Ref Bool
  pending : IO.Ref (List (IO Unit))

private def primary (plan : Plan) (op : String) (args : List String) :
    IO (Test × List String) := do
  let opts ← plan.options.get
  if ["-print", "-print0", "-printf", "-ls", "-delete", "-exec", "-execdir"].contains op then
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
    | "-printf" => return (← formatTest raw, rest)
    | _ => throw (IO.userError s!"unsupported find expression {op}")

/-- Compile a short-circuiting predicate before any side effects. Negation
binds tighter than conjunction (including adjacency), then disjunction. -/
private partial def expression (plan : Plan) (args : List String) (precedence : Nat) :
    IO (Test × List String) := do
  let op :: args := args | throw (IO.userError "missing expression")
  let (first, tail) ← match op with
    | "(" => do
      let (inside, more) ← expression plan args 0
      let ")" :: rest := more | throw (IO.userError "missing closing parenthesis")
      pure (inside, rest)
    | "!" | "-not" => do
      let (test, rest) ← expression plan args 3
      let negate : Test := fun e => do return !(← test e)
      pure (negate, rest)
    | _ => primary plan op args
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
      let ok ← previous e
      if ok == disjunction then return ok
      right e
    rest := more
  return (left, rest)

/-- Track only the current branch so sibling links to the same directory
are both searched. Keep the original paths for predicates and output. -/
private partial def walk (prog root : String) (opts : Options) (test : Test)
    (path : FilePath) (depth : Nat) (ancestors : List FilePath) : IO UInt32 := do
  try
    let follow := opts.follow || (depth == 0 && opts.followRoots)
    let md ← if follow then targetMetadata path else path.symlinkMetadata
    let mut stack := ancestors
    if opts.follow && md.type == .dir then
      let resolved ← IO.FS.realPath path
      if ancestors.contains resolved then
        reportError prog s!"File system loop detected at '{path}'"
        return exitFail
      stack := resolved :: ancestors
    let prune ← IO.mkRef false
    let entry : Entry := { root, path, md, follow, depth, prune }
    let visit : IO Unit := do
      if depth >= opts.minDepth then
        let matched ← test entry
        if matched && opts.implicitPrint then discard (printTest "\n" entry)
    let after := opts.postorder || opts.deletes
    if !after then visit
    let mut status := exitOk
    if md.type == .dir && opts.maxDepth != some depth && !(← prune.get) then
      for child in ← path.readDir do
        -- FilePath.join inserts a slash even if the supplied root already
        -- ends in one. Preserve the original root for -path, -printf and -exec.
        let next : FilePath := if path.toString.endsWith "/" then
          path.toString ++ child.fileName else child.path
        let code ← walk prog root opts test next (depth + 1) stack
        if code != exitOk then status := exitFail
    if after then visit
    return status
  catch e =>
    reportFileError prog path.toString e
    return exitFail

def run : Applet := fun prog args => do
  let usage := "find [-P|-H|-L] [PATH...] [EXPRESSION]"
  if let some code ← handleMetaFlags prog usage (args.take 1) then return code
  let (flags, operands) := args.span (fun arg => ["-P", "-H", "-L"].contains arg)
  let follow := flags.getLast? == some "-L"
  let followRoots := flags.getLast? == some "-H"
  let (roots, tokens) := operands.span fun s =>
    (!s.startsWith "-" || s == "-") && s != "!" && s != "("
  let roots := if roots.isEmpty then ["."] else roots
  try
    let plan : Plan := {
      options := ← IO.mkRef ({ follow, followRoots } : Options)
      failed := ← IO.mkRef false
      pending := ← IO.mkRef []
    }
    let (test, extra) ← if tokens.isEmpty then pure (always, []) else expression plan tokens 0
    unless extra.isEmpty do throw (IO.userError "unexpected closing parenthesis")
    let opts ← plan.options.get
    if opts.prunes && opts.deletes && !opts.postorder then
      throw (IO.userError "-delete makes -prune ineffective, use -depth to confirm")
    for root in roots do
      if (← walk prog root opts test root 0 []) != exitOk then plan.failed.set true
    for flush in (← plan.pending.get).reverse do flush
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
