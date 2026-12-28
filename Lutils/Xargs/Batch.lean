-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.Common
import Lutils.Shared.PathQuote
import Lutils.Xargs.Options

namespace Lutils.Xargs

def Group.marker : Group → Option String
  | .replace text => some text
  | _ => none

/-- A newline only ends a logical line when it finishes a word. Leading
blanks, blank lines and newlines after unquoted blanks do not count for -L. -/
private def wordGroups (s : String) (opts : Options) : Except String (List (List String)) := do
  let replacing := opts.group.marker.isSome
  let mut quote : Option Char := none
  let mut escaped := false
  let mut started := false
  let mut groups := []
  let mut lines := 0
  let mut words := []
  let mut word := ""
  for c in s.toList do
    if escaped then
      word := word.push c
      escaped := false
    else if let some q := quote then
      if c == q then quote := none else word := word.push c
    else if isAsciiSpace c && (!started || !replacing || c == '\n') then
      if !started then continue
      if opts.eof == some word then
        started := false
        break
      words := word :: words
      word := ""
      started := false
      if c == '\n' then
        if let .lines n := opts.group then
          lines := lines + 1
          if lines == n then
            groups := words.reverse :: groups
            words := []
            lines := 0
    else
      started := true
      if c == '\\' then escaped := true
      else if c == '\'' || c == '"' then quote := some c
      else word := word.push c
  if escaped || quote.isSome then throw "unterminated argument"
  if started && opts.eof != some word then words := word :: words
  if !words.isEmpty then groups := words.reverse :: groups
  return groups.reverse

/-- Validate the entire input before starting workers. With an explicit
delimiter each record counts as one line, including empty records. -/
def inputGroups (input : ByteArray) (opts : Options) : Except String (List (List String)) := do
  let some s := String.fromUTF8? input | throw "expected UTF-8 input"
  if opts.delimiter != some nulDelimiter && s.contains Ascii.Control.nul.char then
    throw "NUL in input argument; use -0 for NUL-separated input"
  if let some sep := opts.delimiter then
    if s.isEmpty then return []
    let parts := s.splitOn sep
    return [if s.endsWith sep then parts.dropLast else parts]
  wordGroups s opts

#guard (inputGroups "a 'b c' ''".toUTF8 {}).toOption == some [["a", "b c", ""]]
#guard (inputGroups "a b\n\nc".toUTF8 { group := .replace "{}" }).toOption == some [["a b", "c"]]
#guard (inputGroups "a\nb\x00\x00".toUTF8 { delimiter := some "\x00", group := .replace "{}" }
  ).toOption == some [["a\nb", ""]]
#guard (inputGroups "first\nbad\x00arg".toUTF8 { group := .replace "{}" }).toOption.isNone
#guard (inputGroups "a \nb\n\nc d\nlast".toUTF8 { group := .lines 1 }).toOption ==
  some [["a", "b"], ["c", "d"], ["last"]]
#guard (inputGroups "a STOP\n'ignored".toUTF8 { eof := some "STOP" }).toOption == some [["a"]]

/-- Build one invocation and return the unconsumed input without preparing
any later invocations. An unlimited batch can use all items directly. -/
private def nextBatch (fixed items : List String) (replace : Option String) (limit : Option Nat) :
    List String × List String :=
  match replace, limit with
  | some marker, _ => (fixed.map (·.replace marker (items.headD "")), items.drop 1)
  | none, some n => (fixed ++ items.take n, items.drop n)
  | none, none => (fixed ++ items, [])

/-- A bounded batch preserves input order and counts only input arguments. -/
private theorem nextBatch_limit (fixed items : List String) (n : Nat) :
    let batch := nextBatch fixed items none (some n)
    batch.1 ++ batch.2 = fixed ++ items ∧ batch.1.length = fixed.length + min n items.length := by
  constructor
  · simp only [nextBatch, List.append_assoc, List.take_append_drop]
  · simp only [nextBatch, List.length_append, List.length_take]

#guard nextBatch ["-v"] ["a", "", "c"] none (some 2) == (["-v", "a", ""], ["c"])
#guard nextBatch ["{}:{}"] ["a b", "c"] (some "{}") none == (["a b:a b"], ["c"])
#guard nextBatch ["fixed"] [] none none == (["fixed"], [])

/-- Every string in argv, including the command, has a terminating NUL. -/
private def argumentBytes (arg : String) : Nat := arg.utf8ByteSize + 1

def argvBytes (args : List String) : Nat := (args.map argumentBytes).sum

theorem argvBytes_cons (arg : String) (args : List String) :
    argvBytes (arg :: args) = arg.utf8ByteSize + 1 + argvBytes args := by
  simp [argvBytes, argumentBytes]

#guard argvBytes ["echo", "", "é"] == 9

theorem argvBytes_append (fixed items : List String) :
    argvBytes (fixed ++ items) = argvBytes fixed + argvBytes items := by
  simp only [argvBytes, List.map_append, List.sum_append_nat]

private def fitCount (items : List String) (limit : Option Nat) (room : Nat) (strict : Bool) :
    Except String Nat := do
  let mut count := 0
  let mut left := room
  for item in items do
    if limit == some count then break
    let bytes := argumentBytes item
    if bytes > left then
      if count == 0 then throw "argument line too long"
      if strict then throw "argument list too long"
      break
    count := count + 1
    left := left - bytes
  return count

/-- Only -L creates hard boundaries in word mode. Within one group, -n and
-s may shorten a batch. Substitution is checked after expanding the marker. -/
def nextCommand (opts : Options) (cmd : String) (fixed : List String) (groups : List (List String)) :
    Except String (List String × List (List String)) := do
  let items := groups.headD []
  let (limit, strict) := match opts.group with
    | .args n => (some n, opts.strict)
    | .lines n => (if opts.delimiter.isSome then some n else none, true)
    | _ => (none, false)
  let mut bound := limit
  if let some size := opts.maxChars then
    if opts.group.marker.isNone then
      let used := argvBytes (cmd :: fixed)
      if used > size then throw "cannot fit single argument within argument list size limit"
      bound := some (← fitCount items limit (size - used) strict)
  let (argv, rest) := nextBatch fixed items opts.group.marker bound
  if let some size := opts.maxChars then
    if opts.group.marker.isSome && argvBytes (cmd :: argv) > size then throw "argument list too long"
  let more := groups.drop 1
  return (argv, if rest.isEmpty then more else rest :: more)

#guard (nextCommand { maxChars := some 10 } "echo" ["x"] [["é", "a"]]).toOption ==
  some (["x", "é"], [["a"]])
#guard (nextCommand { maxChars := some 7, group := .lines 1 } "echo" [] [["a", "b"]]).toOption.isNone
#guard (nextCommand { group := .lines 2, delimiter := some ":" } "echo" [] [["a", "", "b"]]
  ).toOption == some (["a", ""], [["b"]])

private def traceArg (unicode : Bool) (arg : String) : String :=
  let special := arg.toList.any fun c =>
    c == ' ' || needsShellEscape unicode c ||
      "!\"$&'()*;<=>?[\\^`|".contains c
  if special || arg.isEmpty || arg.startsWith "#" || arg.startsWith "~" || arg == "{" || arg == "}"
  then shellQuotePath arg unicode else arg

def traceCommand (unicode : Bool) (cmd : String) (argv : List String) : String :=
  " ".intercalate ((cmd :: argv).map (traceArg unicode))

#guard traceCommand false "printf" ["<%s>", "a b", "", "c"] == "printf '<%s>' 'a b' '' c"

end Lutils.Xargs
