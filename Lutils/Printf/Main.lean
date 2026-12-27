-- SPDX-License-Identifier: Apache-2.0
/- printf utility implementation. -/
import Batteries.Data.Except
import Lutils.Echo.Main
import Lutils.Printf.Number
import Lutils.Shared.PathQuote

namespace Lutils
namespace Printf

/-- Unlike diagnostics, `%q` leaves ordinary shell words unquoted. -/
private def shellWord (unicode : Bool) (s : String) : String :=
  let special (c : Char) :=
    c.toNat < 32 || (c.toNat ≥ 127 && (!unicode || c.toNat < 160)) ||
      " !\"$&'()*;<=>?[\\^`|".contains c
  if s.isEmpty || s.startsWith "#" || s.startsWith "~" || s == "{" || s == "}" ||
      s.toList.any special then shellQuotePath s unicode
  else s

/-- Render one pass and return the arguments for the next pass. A literal-only
format or a `\c` in a `%b` argument ends repetition, even with arguments left. -/
def scanFormat (unicode : Bool) :
    List Char → List String → String → Bool → Except String (String × List String)
  | [], args, out, consumed => .ok (out, if consumed then args else [])
  | c :: cs, args, out, consumed =>
    if c ≠ '%' then scanFormat unicode cs args (out.push c) consumed
    else
      let value := args.headD ""
      match cs with
      | [] => .error "incomplete conversion"
      | '%' :: tail => scanFormat unicode tail args (out.push '%') consumed
      | 's' :: tail => scanFormat unicode tail args.tail (out ++ value) true
      | 'c' :: tail => scanFormat unicode tail args.tail (out.push (value.toList.headD '\x00')) true
      | 'q' :: tail =>
        let word := if args.isEmpty then "" else shellWord unicode value
        scanFormat unicode tail args.tail (out ++ word) true
      | 'b' :: tail =>
        let expanded := expandEchoEscapesFast value
        let out := out ++ expanded.text
        if expanded.stopped then .ok (out, [])
        else scanFormat unicode tail args.tail out true
      | numeric => do
        let mods := numeric.takeWhile (fun ch => ch.isDigit || "-+ #.".contains ch)
        let some spec := numeric[mods.length]? | throw "incomplete conversion"
        let text ← renderNumber mods spec value
        scanFormat unicode (numeric.drop (mods.length + 1)) args.tail (out ++ text) true
termination_by fmt _ _ _ => fmt.length
decreasing_by all_goals simp <;> omega

/-- Doubling every percent in a literal prefix prints it verbatim without
consuming arguments or changing how the remaining format is interpreted. -/
theorem scanFormat_literal (unicode : Bool) (text suffix : List Char) (args : List String)
    (out : String) (consumed : Bool) :
    scanFormat unicode (text.flatMap (fun c => if c = '%' then ['%', '%'] else [c]) ++ suffix)
        args out consumed =
      scanFormat unicode suffix args (text.foldl String.push out) consumed := by
  induction text generalizing out with
  | nil => simp
  | cons c cs ih =>
    by_cases h : c = '%'
    · subst c
      simp [scanFormat, ih]
    · simp [h]
      rw [scanFormat.eq_def]
      simp [h, ih]

#guard scanFormat true "%%:%s%d".toList ["a", "-2", "b"] "" false = .ok ("%:a-2", ["b"])
#guard scanFormat true "%%".toList ["unused"] "" false = .ok ("%", [])
#guard scanFormat true "%s%i%c".toList [] "" false = .ok ("0\x00", [])
#guard scanFormat true "%c%b".toList ["λx", "\\n"] "" false = .ok ("λ\n", [])
#guard scanFormat true "%b%d".toList ["a\\cb", "bad"] "" false = .ok ("a", [])
#guard scanFormat true "abc%".toList [] "" false = .error "incomplete conversion"
#guard scanFormat true "%d".toList ["bad"] "" false = .error "invalid integer: 'bad'"
#guard scanFormat true "%Z".toList [] "" false = .error "unsupported conversion %Z"
#guard scanFormat true "%q:%q:%q:%q".toList ["", "a b", "word"] "" false =
  .ok ("'':'a b':word:", [])
#guard scanFormat true "%08x:%d".toList ["17", "0x2a", "next"] "" false =
  .ok ("00000011:42", ["next"])
#guard scanFormat true "%#06X/%+.4i".toList ["052", "-0xF"] "" false =
  .ok ("0X002A/-0015", [])
#guard scanFormat true "%.3f:%.0f".toList ["1.25", "2.5"] "" false = .ok ("1.250:2", [])
#guard scanFormat true "%10001d".toList [] "" false = .error "width or precision too large"

end Printf

def runPrintf : Applet := fun prog args => do
  let args := if args.head? == some "--" then args.drop 1 else args
  let format :: values := args | do
    reportError prog "missing format"
    return exitFail
  let format := (expandEchoEscapesFast format).text.toList
  let unicode ← if format.contains 'q' then unicodeLocale else pure false
  try
    let mut rest := values
    repeat
      match Printf.scanFormat unicode format rest "" false with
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
