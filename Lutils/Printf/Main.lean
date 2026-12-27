-- SPDX-License-Identifier: Apache-2.0
/- printf utility implementation. -/
import Lutils.Echo.Main

namespace Lutils

private def printFormat (format : String) (arguments : List String) : IO Unit := do
  let mut rest := arguments
  repeat
    let mut percent := false
    let mut consumed := false
    let mut output := ""
    for c in format.toList do
      if !percent then
        if c == '%' then percent := true else output := output.push c
        continue
      percent := false
      if c == '%' then
        output := output.push '%'
        continue
      let value := rest.headD ""
      rest := rest.drop 1
      consumed := true
      match c with
      | 's' => output := output ++ value
      | 'c' => output := output.push (value.toList.headD '\x00')
      | 'b' =>
          let expanded := expandEchoEscapesFast value
          output := output ++ expanded.text
          if expanded.stopped then
            putStr output
            return ()
      | 'i' | 'd' =>
          let some n := (if value.isEmpty then "0" else value).toInt?
            | throw (IO.userError s!"invalid integer: '{value}'")
          output := output ++ toString n
      | _ => throw (IO.userError s!"unsupported conversion %{c}")
    if percent then throw (IO.userError "incomplete conversion")
    putStr output
    if rest.isEmpty || !consumed then break

def runPrintf : Applet := fun prog args => do
  let args := if args.head? == some "--" then args.drop 1 else args
  let format :: values := args | do
    reportError prog "missing format"
    return exitFail
  try
    printFormat (expandEchoEscapesFast format).text values
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `printf`. -/
abbrev PrintfApplet := AppletTag "printf" runPrintf

end Lutils
