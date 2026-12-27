-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

open Linux

@[extern "lu_mv_same_file"] private opaque sameOpenFile
    (source target : @& String) (followSource : Bool) : IO Bool

private def holdsFile (pid : Nat) (files : List String) : IO Bool := do
  let dir := s!"/proc/{pid}/fd"
  let .ok descriptors ← (entries dir).toBaseIO | return false
  for fd in descriptors do
    let link := dir ++ "/" ++ fd
    for file in files do
      -- Follow the procfs link and compare device and inode. Descriptors
      -- can disappear or become inaccessible between readdir and stat.
      if let .ok true ← (sameOpenFile link file true).toBaseIO then return true
  return false

def runFuser : Applet := linuxApplet "fuser [-s] FILE..." fun args => do
  let opts ← TextApplet.parse args ["-s"] []
  if opts.operands.isEmpty then usageError
  let mut files := []
  for name in opts.operands do
    -- The comparison helper uses lstat on its second argument.
    let file ← IO.FS.realPath name
    if (← file.metadata).type != .file then
      throw (IO.userError s!"{name}: expected a regular file")
    files := file.toString :: files
  let self := (← IO.Process.getPID).toNat
  let mut found := false
  for pid in ((← entries "/proc").filterMap String.toNat?).mergeSort do
    if pid == self then continue
    if ← holdsFile pid files then
      if opts.has "-s" then return exitOk
      found := true
      putStr s!"{pid} "
  unless found do return exitFail
  IO.println ""
  return exitOk

abbrev FuserApplet := AppletTag "fuser" runFuser

end Lutils
