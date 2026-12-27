-- SPDX-License-Identifier: Apache-2.0
/- [ utility implementation. -/
import Lutils.Test.Main
import Lutils.Shared.Link

namespace Lutils

def runBracket : Applet := fun prog args => do
  match args.reverse with
  | "]" :: rest => runTest prog rest.reverse
  | _ =>
      let closing ← linkQuote "]"
      reportError prog s!"missing {closing}"
      return exitUsage

/-- Standalone entry point for `[`. -/
abbrev BracketApplet := AppletTag "[" runBracket

end Lutils
