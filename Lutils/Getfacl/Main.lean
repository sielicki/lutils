/- getfacl utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runGetfacl : Applet := command "getfacl [-c|-cp] FILE..." fun args => do
  let compact := ["-c", "-cp", "-pc", "--omit-header"].contains (args.headD "")
  let files := if compact then args.drop 1 else args
  forPaths files fun path => do
    let acl ← accessAcl path ""
    if !compact then IO.println s!"# file: {path}"
    IO.print acl

/-- Multicall registration for `getfacl`. -/
abbrev GetfaclApplet := AppletTag "getfacl" runGetfacl

end Lutils
