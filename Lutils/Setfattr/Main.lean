-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_setfattr"] private opaque changeAttribute
    (path key : @& String) (value : @& Option String) (noFollow : Bool) : IO Unit

def runSetfattr : Applet :=
  TextApplet.run "setfattr [-h] (-n NAME [-v VALUE] | -x NAME) FILE..." fun args => do
    let opts ← TextApplet.parse args ["-h"] ["-n", "-x", "-v"]
    let setting := opts.options.any (·.1 == "-n")
    let removing := opts.options.any (·.1 == "-x")
    if opts.operands.isEmpty || setting == removing ||
        (removing && opts.options.any (·.1 == "-v")) then
      throw (IO.userError "expected -n NAME [-v VALUE] or -x NAME and at least one file")
    let key := opts.get (if removing then "-x" else "-n") ""
    unless key.startsWith "user." && key != "user." do
      throw (IO.userError "expected a user.* attribute name")
    let value := if removing then none else some (opts.get "-v" "")
    let mut code := exitOk
    for path in opts.operands do
      try changeAttribute path key value (opts.has "-h")
      catch e =>
        reportFileError "setfattr" path e
        code := exitFail
    return code

abbrev SetfattrApplet := AppletTag "setfattr" runSetfattr

end Lutils
