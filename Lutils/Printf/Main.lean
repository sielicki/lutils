-- SPDX-License-Identifier: Apache-2.0
/- printf utility implementation. -/
import Batteries.Data.Except
import Lutils.Echo.Main

namespace Lutils
namespace Printf

/-- Render one pass and return the arguments for the next pass. A literal-only
format or a `\c` in a `%b` argument ends repetition, even with arguments left. -/
def scanFormat : List Char → List String → String → Bool → Except String (String × List String)
  | [], args, out, consumed => .ok (out, if consumed then args else [])
  | c :: cs, args, out, consumed =>
    if c ≠ '%' then scanFormat cs args (out.push c) consumed
    else
      let value := args.headD ""
      match cs with
      | [] => .error "incomplete conversion"
      | '%' :: tail => scanFormat tail args (out.push '%') consumed
      | 's' :: tail => scanFormat tail args.tail (out ++ value) true
      | 'c' :: tail => scanFormat tail args.tail (out.push (value.toList.headD '\x00')) true
      | 'b' :: tail =>
        let expanded := expandEchoEscapesFast value
        let out := out ++ expanded.text
        if expanded.stopped then .ok (out, [])
        else scanFormat tail args.tail out true
      | 'i' :: tail | 'd' :: tail =>
        match (if value.isEmpty then "0" else value).toInt? with
        | some n => scanFormat tail args.tail (out ++ toString n) true
        | none => .error s!"invalid integer: '{value}'"
      | spec :: _ => .error s!"unsupported conversion %{spec}"

/-- Doubling every percent in a literal prefix prints it verbatim without
consuming arguments or changing how the remaining format is interpreted. -/
theorem scanFormat_literal (text suffix : List Char) (args : List String)
    (out : String) (consumed : Bool) :
    scanFormat (text.flatMap (fun c => if c = '%' then ['%', '%'] else [c]) ++ suffix)
        args out consumed =
      scanFormat suffix args (text.foldl String.push out) consumed := by
  induction text generalizing out with
  | nil => simp
  | cons c cs ih =>
    by_cases h : c = '%'
    · subst c
      simp [scanFormat, ih]
    · simp [h]
      rw [scanFormat.eq_def]
      simp [h, ih]

#guard scanFormat "%%:%s%d".toList ["a", "-2", "b"] "" false = .ok ("%:a-2", ["b"])
#guard scanFormat "%%".toList ["unused"] "" false = .ok ("%", [])
#guard scanFormat "%s%i%c".toList [] "" false = .ok ("0\x00", [])
#guard scanFormat "%c%b".toList ["λx", "\\n"] "" false = .ok ("λ\n", [])
#guard scanFormat "%b%d".toList ["a\\cb", "bad"] "" false = .ok ("a", [])
#guard scanFormat "abc%".toList [] "" false = .error "incomplete conversion"
#guard scanFormat "%d".toList ["bad"] "" false = .error "invalid integer: 'bad'"
#guard scanFormat "%q".toList [] "" false = .error "unsupported conversion %q"

end Printf

def runPrintf : Applet := fun prog args => do
  let args := if args.head? == some "--" then args.drop 1 else args
  let format :: values := args | do
    reportError prog "missing format"
    return exitFail
  let format := (expandEchoEscapesFast format).text.toList
  try
    let mut rest := values
    repeat
      match Printf.scanFormat format rest "" false with
      | .error msg =>
        reportError prog msg
        return exitFail
      | .ok (output, next) =>
        putStr output
        if next.isEmpty then break
        rest := next
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `printf`. -/
abbrev PrintfApplet := AppletTag "printf" runPrintf

end Lutils
