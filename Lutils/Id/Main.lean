-- SPDX-License-Identifier: Apache-2.0
/- id utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runId : Applet := command "id [-u|-g] [-n]" fun args => do
  let mut user := false
  let mut group := false
  let mut names := false
  for arg in args do
    if !arg.startsWith "-" || arg == "-" then invalid "expected an option"
    for c in (arg.drop 1).toString.toList do
      match c with
      | 'u' => user := true
      | 'g' => group := true
      | 'n' => names := true
      | _ => invalid s!"unknown option '{c}'"
  if user && group then invalid "choose either -u or -g"
  if user then IO.println (← identity (if names then "user" else "uid"))
  else if group then IO.println (← identity (if names then "group" else "gid"))
  else if names then invalid "specify -u or -g with -n"
  else IO.println s!"uid={← identity "uid"}({← identity "user"}) gid={← identity "gid"}({← identity "group"})"

/-- Standalone entry point for `id`. -/
abbrev IdApplet := AppletTag "id" runId

end Lutils
