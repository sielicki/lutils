-- SPDX-License-Identifier: Apache-2.0
/- date utility implementation. -/
import Lutils.Shared.DateFormat

namespace Lutils

private def dateOptions (args : List String) : Except String (UnixTime.Source × String) := do
  let opts ← TextApplet.parseArgs args ["-u", "--utc", "-Iseconds", "--iso-8601=seconds"] ["-d", "--date"]
  let source ← UnixTime.parse (opts.get "-d" (opts.get "--date" "now"))
  let iso := opts.has "-Iseconds" || opts.has "--iso-8601=seconds"
  if iso && !opts.operands.isEmpty then throw "multiple output formats"
  let format ← match opts.operands with
    | [] => pure (if iso then dateFormat% "%FT%T+00:00" else dateFormat% "%a %b %e %T %Z %Y")
    | [f] => if f.startsWith "+" then pure (f.drop 1).copy else throw "expected +FORMAT"
    | _ => throw "extra operand"
  return (source, format)

#guard (dateOptions ["-Iseconds", "+%T"]).toOption.isNone
#guard (dateOptions ["-d", "@0", "+%F"]).toOption.map Prod.snd == some "%F"
#guard (dateOptions ["+%1025N"]).toOption.map Prod.snd == some "%1025N"

def runDate : Applet := TextApplet.run "date [-u] [-Iseconds] [-d DATE] [+FORMAT]" fun args => do
  let (source, format) ← IO.ofExcept (dateOptions args)
  let stamp ← source.resolve
  let nanos := padLeft 9 '0' (toString stamp.nanos.val)
  IO.println (← IO.ofExcept (formatDate stamp.seconds nanos format))
  return exitOk

/-- Standalone entry point for `date`. -/
abbrev DateApplet := AppletTag "date" runDate

end Lutils
