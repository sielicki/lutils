-- SPDX-License-Identifier: Apache-2.0
/- nice utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runNice : Applet := command "nice [-n ADJUSTMENT] [COMMAND...]" fun args => do
  match args with
  | [] => IO.println (← currentNice)
  | "-n" :: n :: cmd =>
      let level ← priority n
      launch "nice" (toString level) cmd
  | flag :: _ =>
      if flag.startsWith "-" then invalid "expected -n ADJUSTMENT"
      launch "nice" "30" args

/-- Standalone entry point for `nice`. -/
abbrev NiceApplet := AppletTag "nice" runNice

end Lutils
