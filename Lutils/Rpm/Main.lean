-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Rpm
import Lutils.Shared.TextApplet

namespace Lutils
namespace Rpm

private def configFileBit : Nat := 0
private def docFileBit : Nat := 1

private inductive Query where
  | name
  | files (flagBit : Option Nat)
  deriving DecidableEq

private def parseQuery (args : List String) : Except String (Query × List String) := do
  let mode :: files := args | throw "expected query"
  if files.isEmpty then throw "expected package query"
  match mode with
  | "-qp" => return (.name, files)
  | "-qpl" => return (.files none, files)
  | "-qpc" => return (.files (some configFileBit), files)
  | "-qpd" => return (.files (some docFileBit), files)
  | _ => throw "expected package query"

#guard parseQuery ["-qpd", "a", "b"] = .ok (.files (some 1), ["a", "b"])
#guard parseQuery ["-qp"] = .error "expected package query"
#guard parseQuery ["-i", "file"] = .error "expected package query"

private def nameTag : Nat := 1000
private def versionTag : Nat := 1001
private def releaseTag : Nat := 1002
private def fileFlagsTag : Nat := 1037
private def dirIndexesTag : Nat := 1116
private def baseNamesTag : Nat := 1117
private def dirNamesTag : Nat := 1118

private def Header.packageName (h : Header) : Except String String := do
  let name ← h.stringTag nameTag
  let version ← h.stringTag versionTag
  let release ← h.stringTag releaseTag
  return s!"{name}-{version}-{release}"

/-- Validate the whole file table before printing. Keep directory strings shared
until each line is written, even when many files use the same directory. -/
private def Header.fileList (h : Header) (flagBit : Option Nat) :
    Except String (Array (String × String)) := do
  let files ← h.strings baseNamesTag
  let dirs ← h.strings dirNamesTag
  let indices ← h.numbers dirIndexesTag
  let flags ← h.numbers fileFlagsTag
  unless indices.size == files.size && flags.size == files.size do
    throw "inconsistent RPM file tables"
  let mut rows := #[]
  for file in files, dir in indices, attrs in flags do
    let some path := dirs[dir]? | throw "invalid RPM directory index"
    if let some bit := flagBit then
      unless attrs.testBit bit do continue
    rows := rows.push (path, file)
  return rows

end Rpm

def runRpm : Applet := TextApplet.run "rpm -qp[lcd] PACKAGE.rpm..." fun args => do
  let (query, files) ← IO.ofExcept (Rpm.parseQuery args)
  for path in files do
    let header ← IO.ofExcept (Rpm.parse (← readOperandBytes path) path)
    match query with
    | .name => IO.println (← IO.ofExcept header.packageName)
    | .files flagBit =>
      for (dir, file) in ← IO.ofExcept (header.fileList flagBit) do
        IO.println (dir ++ file)
  return exitOk

abbrev RpmApplet := AppletTag "rpm" runRpm

end Lutils
