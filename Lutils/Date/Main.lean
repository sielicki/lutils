-- SPDX-License-Identifier: Apache-2.0
/- date utility implementation. -/
import Lutils.Shared.DateFormat

namespace Lutils

def runDate : Applet := TextApplet.run "date [-u] [-Iseconds] [-d DATE] [+FORMAT]" fun args => do
  let opts ← TextApplet.parse args ["-u", "--utc", "-Iseconds", "--iso-8601=seconds"] ["-d", "--date"]
  let value := opts.get "-d" (opts.get "--date" "now")
  let stamp ← UnixTime.resolve value
  let seconds := stamp.seconds
  let nanos := padLeft 9 '0' (toString stamp.nanos.val)
  let iso := opts.has "-Iseconds" || opts.has "--iso-8601=seconds"
  if iso && !opts.operands.isEmpty then throw (IO.userError "multiple output formats")
  let format ← match opts.operands with
    | [] => pure (if iso then "%FT%T+00:00" else "%a %b %e %T %Z %Y")
    | [f] => if f.startsWith "+" then pure (f.drop 1).copy else throw (IO.userError "expected +FORMAT")
    | _ => throw (IO.userError "extra operand")
  putStr ((← formatDate seconds nanos format) ++ "\n")
  return exitOk

/-- Standalone entry point for `date`. -/
abbrev DateApplet := AppletTag "date" runDate

end Lutils
