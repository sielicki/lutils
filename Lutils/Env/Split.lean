-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils.Env

inductive Piece where
  | text (value : String)
  | reference (name : String)
  | boundary

private def escape : Char → Option Char
  | 'f' => some '\x0c'
  | 'n' => some '\n'
  | 'r' => some '\r'
  | 't' => some '\t'
  | 'v' => some '\x0b'
  | '_' => some ' '
  | c => if "#$\\\"'".contains c then some c else none

private def variable? (rest : List Char) : Option (String × List Char) := do
  let '{' :: first :: more := rest | none
  guard (first.isAlphanum && !first.isDigit || first == '_')
  let (name, '}' :: tail) := more.span (fun c => c.isAlphanum || c == '_') | none
  return (String.ofList (first :: name), tail)

/-- Tokenize before looking up variables. Quotes can start an empty argument,
and a variable's value is never interpreted as more split-string syntax. -/
def splitParts (raw : String) : Except String (Array Piece) := do
  let mut rest := raw.toList
  let mut quoted : Option Char := none
  let mut parts : Array Piece := #[]
  let mut word := ""
  let mut literal := false
  let mut started := false
  -- Each step consumes a character, an escape, or a complete variable reference.
  for _ in [:raw.length] do
    let c :: more := rest | break
    rest := more
    if quoted.isNone && (isAsciiSpace c || (c == '\\' && more.head? == some '_')) then
      if c == '\\' then rest := more.drop 1
      if literal then parts := parts.push (.text word)
      if started then parts := parts.push .boundary
      word := ""
      literal := false
      started := false
      continue
    if !started && c == '#' then break
    started := true
    if c == '$' && quoted != some '\'' then
      let some (name, tail) := variable? more
        | throw ("only ${VARNAME} expansion is supported, error at: $" ++ String.ofList more)
      if literal then parts := parts.push (.text word)
      parts := parts.push (.reference name)
      rest := tail
      word := ""
      literal := false
      continue
    if quoted.isNone && c == '\\' && more.head? == some 'c' then break
    literal := true
    if quoted == some c then
      quoted := none
    else if quoted.isNone && (c == '\'' || c == '"') then
      quoted := some c
    else if c == '\\' then
      let next :: tail := more | throw "invalid backslash at end of string in -S"
      if quoted == some '\'' && next != '\\' && next != '\'' then
        word := word.push c
        continue
      if next == 'c' then throw "'\\c' must not appear in double-quoted -S string"
      let some value := escape next | throw s!"invalid sequence '\\{next}' in -S"
      word := word.push value
      rest := tail
    else
      word := word.push c
  if quoted.isSome then throw "no terminating quote in -S string"
  if literal then parts := parts.push (.text word)
  return parts

/-- An absent unquoted variable vanishes. A quoted empty string still makes a word. -/
def expand [Monad m] (lookup : String → m (Option String)) (parts : Array Piece) :
    m (List String) := do
  let mut args := []
  let mut word : Option String := none
  for part in parts do
    match part with
    | .boundary =>
      if let some arg := word then args := arg :: args
      word := none
    | .text value => word := some (word.getD "" ++ value)
    | .reference name =>
      if let some value ← lookup name then word := some (word.getD "" ++ value)
  if let some arg := word then args := arg :: args
  return args.reverse

private def exampleWords (raw : String) : Option (List String) := do
  let parts ← (splitParts raw).toOption
  return Id.run (expand (m := Id) (fun name => if name == "X" then some "a b" else none) parts)

#guard exampleWords "cmd '' 'a b' x#y # ignored" == some ["cmd", "", "a b", "x#y"]
#guard exampleWords "one\\_two \"a\\_b\" '\\n' \\#x" == some ["one", "two", "a b", "\\n", "#x"]
#guard exampleWords "${X} ${Y} \"${Y}\" '${X}'" == some ["a b", "", "${X}"]
#guard exampleWords "a b\\c ignored" == some ["a", "b"]
#guard (exampleWords "a '\\x").isNone
#guard (exampleWords "a \\x").isNone
#guard (exampleWords "$X").isNone

end Lutils.Env
