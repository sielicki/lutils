-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Common
import Lutils.Shared.Glob
import Lutils.Shared.Regex

namespace Lutils.Diff

inductive Style where
  | normal | unified | context
  deriving BEq

inductive Space where
  | keep | trailing | collapse | remove
  deriving BEq

structure Options where
  style : Style := .normal
  width : Nat := 3
  labels : List String := []
  space : Space := .keep
  ignoreCase : Bool := false
  blanks : Bool := false
  ignored : List PosixRegex.Program := []
  excluded : List Glob.Pattern := []
  recursive : Bool := false
  brief : Bool := false

/-- End a short option cluster at the first option that takes a value. -/
private def splitShort (arg : String) : List String :=
  if !arg.startsWith "-" || arg.startsWith "--" || arg.length ≤ 2 then [arg]
  else
    let (flags, rest) := arg.toList.tail.span (fun c => "rucbiqwBZ".toList.contains c)
    let words := flags.map (fun c => "-" ++ String.singleton c)
    if rest.isEmpty then words else words ++ ["-" ++ String.ofList rest]

/-- A separate label, pattern or count is data even when it looks like a cluster. -/
private def expand : List String → List String
  | [] => []
  | "--" :: rest => "--" :: rest
  | arg :: rest =>
    let flags := splitShort arg
    if flags.getLast?.any (fun k =>
        ["-U", "-C", "-L", "--label", "-I", "--ignore-matching-lines", "-x", "--exclude"].contains k) then
      match rest with
      | [] => flags
      | value :: tail => flags ++ (value :: expand tail)
    else flags ++ expand rest

open scoped TextApplet in
def parse (args : List String) : Except String (Options × String × String) := do
  let opts ← cli% (expand args) ["-u", "-U" : required, "--unified" : optional,
    "-c", "-C" : required, "--context" : optional, "--color=never",
    "-q", "--brief", "-r", "--recursive", "-i", "--ignore-case",
    "-w", "--ignore-all-space", "-b", "--ignore-space-change", "-Z", "--ignore-trailing-space",
    "-B", "--ignore-blank-lines", "-I" : required, "--ignore-matching-lines" : required,
    "-L" : required, "--label" : required, "-x" : required, "--exclude" : required]
  let has := fun short long => opts.has short || opts.has long
  let mut unified := has "-u" "--unified"
  let mut context := has "-c" "--context"
  let mut width := 3
  let mut labels : List String := []
  let mut ignored : List PosixRegex.Program := []
  let mut excluded : List Glob.Pattern := []
  for (key, value) in opts.options.reverse do
    match key with
    | "-L" | "--label" => labels := value :: labels
    | "-x" | "--exclude" => excluded := Glob.compile value :: excluded
    | "-I" | "--ignore-matching-lines" =>
      ignored := (← PosixRegex.compile value false false) :: ignored
    | _ =>
      width ← TextApplet.parseNatural value
      if key == "-U" || key == "--unified" then unified := true else context := true
  if unified && context then throw "conflicting output style options"
  if labels.length > 2 then throw "multiple output file options"
  let [a, b] := opts.operands | throw "expected two files"
  let style : Style := if unified then .unified else if context then .context else .normal
  let space : Space := if has "-w" "--ignore-all-space" then .remove
    else if has "-b" "--ignore-space-change" then .collapse
    else if has "-Z" "--ignore-trailing-space" then .trailing else .keep
  let options : Options := {
    style
    width
    labels := labels.reverse
    space
    ignored
    excluded
    blanks := has "-B" "--ignore-blank-lines"
    ignoreCase := has "-i" "--ignore-case"
    recursive := has "-r" "--recursive"
    brief := has "-q" "--brief"
  }
  return (options, a, b)

/-- Compare normalized text while keeping original lines for display. -/
def Options.key (opts : Options) (line : String) : String :=
  let text := if opts.ignoreCase then line.toLower else line
  match opts.space with
  | .keep => text
  | .trailing => (text.dropEndWhile isAsciiSpace).copy
  | .remove => String.ofList (text.toList.filter (fun c => !isAsciiSpace c))
  | .collapse =>
    let words := wordsOf text
    let body := " ".intercalate words
    if !words.isEmpty && text.toList.head?.any isAsciiSpace then " " ++ body else body

/-- Each changed line can match a different pattern. Test the original line without its LF. -/
def Options.ignores (opts : Options) (line : String) : Bool :=
  let body := if line.endsWith "\n" then (line.dropEnd 1).copy else line
  (opts.blanks && (body.isEmpty || (opts.space != .keep && body.toList.all isAsciiSpace))) ||
    opts.ignored.any (fun re => !(re.find body.toUTF8 0).isEmpty)

#guard (parse ["-riU0", "-L", "-ur", "--label=B", "--", "-a", "b"]).toOption.any fun (o, a, b) =>
  o.recursive && o.ignoreCase && o.style == .unified && o.width == 0 &&
    o.labels == ["-ur", "B"] && a == "-a" && b == "b"
#guard (parse ["-Ubad", "a", "b"]).toOption.isNone
#guard (parse ["-I", "[", "a", "b"]).toOption.isNone
#guard (parse ["-wBZ", "-I", "ba.", "a", "b"]).toOption.any fun (o, _, _) =>
  o.key " x y\t\n" == "xy" && o.ignores " \t\n" && o.ignores "foo bar\n" && !o.ignores "foo\n"

end Lutils.Diff
