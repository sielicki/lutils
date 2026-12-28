-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Regex.Syntax
import Lutils.Shared.AsciiClass

namespace Lutils.PosixRegex

private abbrev Test := UInt8 → Bool

private def literal (insensitive : Bool) (c : Char) : Expr :=
  let wanted := fold insensitive c.toNat.toUInt8
  .byte fun b => fold insensitive b == wanted

private inductive Member where
  | single (b : UInt8)
  | predicate (test : Test)

/-- In the C locale a collating symbol or equivalence class names one byte. -/
private def member (input : List Char) : Except String (Member × List Char) := do
  match input with
  | '[' :: ':' :: tail =>
    let (name, rest) := tail.span (· != ':')
    let ':' :: ']' :: more := rest | throw "Invalid character class name"
    let some test := Ascii.Class.test? (String.ofList name) | throw "Invalid character class name"
    return (.predicate test, more)
  | '[' :: mark :: tail =>
    if mark == '.' || mark == '=' then
      let c :: close :: ']' :: more := tail | throw "Invalid collation character"
      if close != mark then throw "Invalid collation character"
      return (.single c.toNat.toUInt8, more)
    return (.single '['.toNat.toUInt8, mark :: tail)
  | c :: more => return (.single c.toNat.toUInt8, more)
  | [] => throw "Unmatched [ or [^"

private def inSet (tests : List Test) (insensitive invert : Bool) (b : UInt8) : Bool :=
  let lower := fold insensitive b
  let upper := if insensitive then Ascii.toUpper lower else lower
  (tests.any fun test => test lower || (upper != lower && test upper)) != invert

/-- A leading closing bracket and an edge hyphen are literal. POSIX bracket
expressions treat backslashes as ordinary bytes. -/
private def bracket (input : List Char) (insensitive : Bool) : Except String (Expr × List Char) := do
  let invert := input.head? == some '^'
  let mut rest := if invert then input.drop 1 else input
  let mut tests : List Test := []
  while !rest.isEmpty do
    let c :: tail := rest | break
    if !tests.isEmpty then
      if c == ']' then return (.byte (inSet tests insensitive invert), tail)
      if c == '-' && tail.head? != some ']' then throw "Invalid range end"
    let (first, more) ← member rest
    rest := more
    if let '-' :: next :: later := more then
      if next != ']' then
        let .single lo := first | throw "Invalid range end"
        let (.single hi, remaining) ← member (next :: later) | throw "Invalid range end"
        if lo > hi then throw "Invalid range end"
        tests := (fun b => lo ≤ b && b ≤ hi) :: tests
        rest := remaining
        continue
    match first with
    | .single b => tests := (· == b) :: tests
    | .predicate test => tests := test :: tests
  throw "Unmatched [ or [^"

private def digitStep (value : Nat) (c : Char) : Nat :=
  value * 10 + (c.toNat - '0'.toNat)

-- RE_DUP_MAX is inclusive. Retain the first invalid count as an overflow marker.
private def maxRepetitions : Nat := 32767
private def intervalOverflow : Nat := maxRepetitions + 1

/-- Saturate above RE_DUP_MAX so huge malformed intervals never build huge naturals. -/
def intervalNumber (digits : List Char) (seed : Nat := 0) : Nat :=
  digits.foldl (fun n c => min intervalOverflow (digitStep n c)) (min intervalOverflow seed)

theorem intervalNumber_eq (digits : List Char) (seed : Nat) :
    intervalNumber digits seed = min 32768 (digits.foldl digitStep seed) := by
  induction digits generalizing seed with
  | nil => rfl
  | cons c rest ih =>
    simp only [intervalNumber, List.foldl_cons, show intervalOverflow = 32768 by rfl]
    rw [show min 32768 (digitStep (min 32768 seed) c) = min 32768 (digitStep seed c) by
      unfold digitStep
      omega]
    exact ih (digitStep seed c)

private def interval (input : List Char) (extended : Bool) :
    Except String (Nat × Option Nat × List Char) := do
  let (digits, tail) := input.span Char.isDigit
  let low := intervalNumber digits
  let mut high := some low
  let mut rest := tail
  if let ',' :: more := tail then
    let (upper, ending) := more.span Char.isDigit
    high := if upper.isEmpty then none else some (intervalNumber upper)
    rest := ending
  else if digits.isEmpty then throw "Invalid content of \\{\\}"
  if !extended then
    let '\\' :: more := rest | throw "Unmatched \\{"
    rest := more
  let '}' :: more := rest | throw "Invalid content of \\{\\}"
  if low > maxRepetitions || high.getD low > maxRepetitions then throw "Regular expression too big"
  if high.getD low < low then throw "Invalid content of \\{\\}"
  return (low, high, more)

private def escaped (c : Char) (insensitive : Bool) (closed : List Nat) : Except String Expr := do
  match c with
  | 'w' | 'W' => return .byte fun b => word b == (c == 'w')
  | 's' | 'S' => return .byte fun b => Ascii.isSpace b == (c == 's')
  | 'b' => return .anchor .boundary
  | 'B' => return .anchor .nonBoundary
  | '<' => return .anchor .beginWord
  | '>' => return .anchor .endWord
  | '`' => return .anchor .beginLine
  | '\'' => return .anchor .endLine
  | _ =>
    if c.isDigit && c != '0' then
      let index := c.toNat - '0'.toNat
      unless closed.contains index do throw "Invalid back reference"
      return .reference index
    return literal insensitive c

private structure Frame where
  pieces : List Expr := []
  branches : List Expr := []

private def Frame.push (f : Frame) (expr : Expr) : Frame :=
  { f with pieces := expr :: f.pieces }

private def Frame.branch (f : Frame) : Expr :=
  match f.pieces with
  | [] => .empty
  | last :: more => more.foldl (fun right left => .concat left right) last

private def Frame.finish (f : Frame) : Expr :=
  f.branches.foldl (fun right left => .choice left right) f.branch

private def quantify (frame : Frame) (c : Char) (input : List Char) (extended : Bool) :
    Except String (Frame × List Char) := do
  match frame.pieces with
  | [] | .anchor _ :: _ =>
    if extended || c == '{' then throw "Invalid preceding regular expression"
    return (frame.push (literal false c), input)
  | body :: earlier =>
    if !extended && (c == '*' || c == '{') then
      if let .times .. := body then throw "Invalid preceding regular expression"
    let (low, high, rest) ← match c with
      | '{' => interval input extended
      | '+' => pure (1, none, input)
      | '?' => pure (0, some 1, input)
      | _ => pure (0, none, input)
    return ({ frame with pieces := .times body low high :: earlier }, rest)

private def branchEnd : List Char → Bool
  | [] | '\\' :: ')' :: _ | '\\' :: '|' :: _ => true
  | _ => false

/-- Parse the C-locale byte syntax used by sed, tar and find. The explicit
stack assigns capture numbers on opening and permits references only after
closing. In BRE, a caret and dollar are anchors only at branch boundaries. -/
def parse (pattern : String) (extended insensitive : Bool) (emacs : Bool := false) :
    Except String (Expr × Nat) := do
  let bytes := pattern.toUTF8.data.toList.takeWhile (· != 0)
  let mut rest := bytes.map fun b => Char.ofNat b.toNat
  let mut frame : Frame := {}
  let mut stack : List (Nat × Frame) := []
  let mut groups := 0
  let mut closed : List Nat := []
  while !rest.isEmpty do
    let first :: tail := rest | break
    let quoted := first == '\\'
    let c :: more := (if quoted then tail else rest) | throw "Trailing backslash"
    rest := more
    -- These operators are escaped in basic syntax and bare in extended syntax.
    let op := quoted != extended
    -- GNU tac uses Emacs syntax. Groups and alternation are escaped, + and ?
    -- are bare, braces are literal, and dot excludes newline.
    let quantifyOp := if emacs then !quoted && (c == '+' || c == '?')
      else op && (c == '+' || c == '?' || c == '{')
    if op && c == '(' then
      groups := groups + 1
      stack := (groups, frame) :: stack
      frame := {}
    else if op && c == ')' then
      match stack with
      | (index, parent) :: outer =>
        frame := parent.push (.capture index frame.finish)
        stack := outer
        if index ≤ captureLimit then closed := index :: closed
      | [] =>
        if !extended then throw "Unmatched ) or \\)"
        frame := frame.push (literal insensitive c)
    else if op && c == '|' then
      frame := { branches := frame.branch :: frame.branches }
    else if (!quoted && c == '*') || quantifyOp then
      let (next, tail) ← quantify frame c rest extended
      frame := next
      rest := tail
    else if quoted then
      frame := frame.push (← escaped c insensitive closed)
    else if c == '[' then
      let (expr, tail) ← bracket rest insensitive
      frame := frame.push expr
      rest := tail
    else if c == '^' && (extended || frame.pieces.isEmpty) then
      frame := frame.push (.anchor .beginLine)
    else if c == '$' && (extended || branchEnd rest) then
      frame := frame.push (.anchor .endLine)
    else if c == '.' then
      frame := frame.push (.byte (· != (if emacs then Ascii.Control.lf.byte else Ascii.Control.nul.byte)))
    else frame := frame.push (literal insensitive c)
  unless stack.isEmpty do throw "Unmatched ( or \\("
  return (frame.finish, groups)

#guard match parse "\\(a\\|b\\)\\{2,3\\}\\1" false false with
  | .ok (.concat (.times (.capture 1 (.choice _ _)) 2 (some 3)) (.reference 1), 1) => true
  | _ => false
#guard match parse "((a)b)\\2" true false with
  | .ok (.concat (.capture 1 (.concat (.capture 2 _) _)) (.reference 2), 2) => true
  | _ => false
#guard match parse "*$x" false false with
  | .ok (.concat (.byte star) (.concat (.byte dollar) _), 0) => star 42 && dollar 36
  | _ => false
#guard match parse "[]a-c[:digit:]-]" true true with
  | .ok (.byte test, _) => test 93 && test 66 && test 53 && test 45 && !test 68
  | _ => false
#guard match parse "[^[:upper:]]" false true with
  | .ok (.byte test, _) => !test 97 && test 33
  | _ => false
#guard match parse "\\<\\w+\\>" true false with
  | .ok (.concat (.anchor .beginWord) (.concat (.times (.byte test) 1 none)
      (.anchor .endWord)), _) => test 95 && !test 45
  | _ => false
#guard (parse "a{32767,}" true false).toOption.isSome
#guard (parse "a{1,32767}" true false).toOption.isSome
#guard (parse "a{1,32768}" true false).toOption.isNone
#guard ["(", "[", "[z-a]", "[[:bad:]]", "a{9,2}", "a{32768}", "(\\1)", "\\", "*"].all
  (fun pattern => (parse pattern true false).toOption.isNone)
#guard (parse "\\)" false false).toOption.isNone

end Lutils.PosixRegex
