-- SPDX-License-Identifier: Apache-2.0
/- expr utility implementation. -/
import Lutils.Shared.Locale
import Lutils.Shared.Regex
import Lutils.Shared.TextApplet

namespace Lutils
namespace Expr

/-- The first accepted character is numbered from one. Zero means no match. -/
def firstPosition (xs : List α) (accept : α → Bool) : Nat :=
  ((xs.findIdx? accept).map Nat.succ).getD 0

theorem firstPosition_eq (xs : List α) (accept : α → Bool) (i : Nat) :
    firstPosition xs accept = i + 1 ↔
      ∃ h : i < xs.length, accept xs[i] ∧
        ∀ j (hj : j < i), ¬ accept (xs[j]'(Nat.lt_trans hj h)) := by
  rw [← List.findIdx?_eq_some_iff_getElem]
  unfold firstPosition
  cases xs.findIdx? accept <;> simp

private def index (unicode : Bool) (s chars : String) : Nat :=
  if unicode then firstPosition s.toList (Std.HashSet.ofList chars.toList).contains
  else firstPosition s.toUTF8.data.toList (Std.HashSet.ofList chars.toUTF8.data.toList).contains

/-- Invalid positions or lengths yield an empty value. In the C locale a
slice can end in the middle of a UTF-8 character, so keep the exact bytes. -/
private def substr (unicode : Bool) (s pos len : String) : ByteArray :=
  match pos.toNat?, len.toNat? with
  | some (start + 1), some count =>
    if unicode then ((s.drop start).take count).copy.toUTF8
    else s.toUTF8.extract start (start + count)
  | _, _ => .empty

private def matchValue (unicode : Bool) (s pattern : String) : Except String ByteArray := do
  let re ← PosixRegex.compile pattern false false
  let input := s.toUTF8
  let bounds := re.matchPrefix input
  if re.captures > 0 then
    return input.extract (bounds[2]?.getD 0) (bounds[3]?.getD 0)
  let stop := bounds[1]?.getD 0
  let length := if unicode then
      input.data.foldl (fun n b => if (b &&& 0xc0) == 0x80 then n else n + 1) 0 0 stop
    else stop
  return (toString length).toUTF8

private def binary (a op b : String) : Except String String := do
  let pair := a.toInt?.bind fun x => b.toInt?.map fun y => (x, y)
  let order := match pair with
    | some (x, y) => compare x y
    | none => compare a b
  match op with
  | "=" => return if order == .eq then "1" else "0"
  | "!=" => return if order != .eq then "1" else "0"
  | ">" => return if order == .gt then "1" else "0"
  | "<" => return if order == .lt then "1" else "0"
  | ">=" => return if order != .lt then "1" else "0"
  | "<=" => return if order != .gt then "1" else "0"
  | _ =>
    let some (x, y) := pair | throw "non-integer argument"
    if (op == "/" || op == "%") && y == 0 then throw "division by zero"
    match op with
    | "+" => return toString (x + y)
    | "-" => return toString (x - y)
    | "*" => return toString (x * y)
    | "/" => return toString (x.tdiv y)
    | "%" => return toString (x.tmod y)
    | _ => throw "syntax error"

def evaluate (unicode : Bool) (args : List String) : Except String ByteArray := do
  match args with
  | [s] => return s.toUTF8
  | ["length", s] => return (toString (if unicode then s.length else s.utf8ByteSize)).toUTF8
  | ["substr", s, pos, len] => return substr unicode s pos len
  | ["index", s, chars] => return (toString (index unicode s chars)).toUTF8
  | ["match", s, pattern] | [s, ":", pattern] => matchValue unicode s pattern
  | [a, op, b] => return (← binary a op b).toUTF8
  | _ => throw "syntax error"

/-- Empty strings and all spellings of integer zero are false. -/
def status (value : ByteArray) : UInt32 :=
  let start := if value.size > 1 && value[0]? == some 45 then 1 else 0
  if value.data.all (· == 48) start then exitFail else exitOk

#guard substr true "aλb" "2" "1" == "λ".toUTF8
#guard substr false "aλb" "2" "1" == ByteArray.mk #[0xce]
#guard (substr true "abc" "-1" "2").isEmpty
#guard index true "aλb" "bc" == 3 && index false "aλb" "bc" == 4
#guard index true "abcd" "db" == 2 && index false "abcd" "" == 0
#guard (evaluate true ["match", "λx", ".*"]).toOption == some "2".toUTF8
#guard (evaluate false ["match", "abc", "b.*"]).toOption == some "0".toUTF8
#guard (evaluate false ["abc", ":", "a\\(b\\)c"]).toOption == some "b".toUTF8
#guard (evaluate false ["match", "abc", "\\(x\\)"]).toOption == some ByteArray.empty
#guard status "-00".toUTF8 == exitFail && status "-".toUTF8 == exitOk

private def run (prog : String) (args : List String) : IO UInt32 := do
  match evaluate (← unicodeLocale) args with
  | .ok value =>
    writeStdout (value.push 10)
    return status value
  | .error msg =>
    reportError prog msg
    return exitUsage

end Expr

def runExpr : Applet := fun prog => TextApplet.run "expr EXPRESSION" (Expr.run prog) prog

/-- Standalone entry point for `expr`. -/
abbrev ExprApplet := AppletTag "expr" runExpr

end Lutils
