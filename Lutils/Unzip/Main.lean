-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_read_zip"] private opaque readZip (file : @& String)
    (members : @& Array String) (output : Bool) : IO Unit

/-- Only read archive members. Never create paths named by an archive. -/
def runUnzip : Applet := TextApplet.run "unzip (-p | -t) ARCHIVE [MEMBER]..." fun args => do
  let opts ← TextApplet.parse args ["-p", "-t", "-q", "-pq", "-qp", "-qt", "-tq"] []
  let print := ["-p", "-pq", "-qp"].any opts.has
  let test := ["-t", "-qt", "-tq"].any opts.has
  if print == test then throw (IO.userError "choose either -p or -t")
  let path :: members := opts.operands | throw (IO.userError "missing archive")
  readZip path members.toArray print
  return exitOk

abbrev UnzipApplet := AppletTag "unzip" runUnzip

end Lutils
