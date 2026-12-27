-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Rpm
import Lutils.Shared.TextApplet

namespace Lutils

private def rpmQuery (header : Rpm.Header) (mode : String) : IO Unit := do
  if mode == "-qp" then
    let name ← header.stringTag 1000
    let version ← header.stringTag 1001
    let release ← header.stringTag 1002
    IO.println s!"{name}-{version}-{release}"
    return
  let files ← header.strings 1117 8
  if files.isEmpty then return
  let dirs ← header.strings 1118 8
  let indices ← header.numbers 1116
  let flags ← header.numbers 1037
  unless indices.size == files.size && flags.size == files.size do
    throw (IO.userError "inconsistent RPM file tables")
  for file in files, dir in indices, attrs in flags do
    let some path := dirs[dir]? | throw (IO.userError "invalid RPM directory index")
    if mode == "-qpc" && !attrs.testBit 0 then continue
    if mode == "-qpd" && !attrs.testBit 1 then continue
    IO.println (path ++ file)

def runRpm : Applet := TextApplet.run "rpm -qp[lcd] PACKAGE.rpm..." fun args => do
  let mode :: files := args | throw (IO.userError "expected query")
  unless ["-qp", "-qpl", "-qpc", "-qpd"].contains mode && !files.isEmpty do
    throw (IO.userError "expected package query")
  for path in files do
    rpmQuery (← Rpm.parse (← readOperandBytes path) path) mode
  return exitOk

abbrev RpmApplet := AppletTag "rpm" runRpm

end Lutils
