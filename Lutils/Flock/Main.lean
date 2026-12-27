-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

-- An inherited descriptor must keep the caller's open file description.
-- Reopening its /proc/self/fd entry would lock an unrelated description.
@[extern "lu_flock_fd"] private opaque flockDescriptor
    (fd : UInt32) (shared unlock nonblock : Bool) : IO Bool

private def openLockFile (path : String) : IO IO.FS.Handle := do
  try IO.FS.Handle.mk path .read
  catch e =>
    let .noFileOrDirectory .. := e | throw e
    IO.FS.Handle.mk path .append

private def lockedCommand (cmd : String) (argv : List String) : IO UInt32 := do
  try
    let child ← IO.Process.spawn { cmd, args := argv.toArray }
    return ← child.wait
  catch e =>
    reportFileError "flock" cmd e
    if let .noFileOrDirectory .. := e then return 127
    return 126

def runFlock : Applet := linuxApplet
    "flock [-sxun] (FD | FILE COMMAND [ARG]... | FILE -c SCRIPT)" fun args => do
  let mut rest := args
  let mut flags := ""
  repeat
    let arg :: more := rest | break
    if arg == "--" then
      rest := more
      break
    if !arg.startsWith "-" || arg == "-" then break
    let short := match arg with
      | "--shared" => "s"
      | "--exclusive" => "x"
      | "--unlock" => "u"
      | "--nonblock" => "n"
      | _ => (arg.drop 1).copy
    unless short.toList.all (fun c => "sxun".contains c) do usageError
    flags := flags ++ short
    rest := more
  let path :: tail := rest | usageError
  let shared := flags.contains 's'
  let unlock := flags.contains 'u'
  let nonblock := flags.contains 'n'
  if (shared && unlock) || ((shared || unlock) && flags.contains 'x') then usageError
  let cmd :: argv := tail | do
    let fd ← number path
    if fd > 2147483647 then usageError
    let ok ← flockDescriptor fd.toUInt32 shared unlock nonblock
    return if ok then exitOk else exitFail
  let shell := cmd == "-c" || cmd == "--command"
  if shell && argv.length != 1 then usageError
  let file ← openLockFile path
  if unlock then file.unlock
  else if nonblock then
    unless ← file.tryLock (!shared) do return exitFail
  else file.lock (!shared)
  try
    if shell then lockedCommand "/bin/sh" ("-c" :: argv)
    else lockedCommand cmd argv
  finally
    file.unlock

abbrev FlockApplet := AppletTag "flock" runFlock

end Lutils
