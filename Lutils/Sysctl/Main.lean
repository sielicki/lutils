import Lutils.Shared.Linux

namespace Lutils

open Linux

def runSysctl : Applet := linuxApplet "sysctl [-n] KEY..." fun args => do
  let (hide, keys) := match args with
    | "-n" :: rest | "--values" :: rest => (true, rest)
    | _ => (false, args)
  if keys.isEmpty then usageError
  for key in keys do
    if key.startsWith "-" then usageError
    unless key.toList.all (fun c => c.isAlphanum || "._-/".contains c) do usageError
    let path := key.replace "." "/"
    unless (path.splitOn "/").all (fun part => !part.isEmpty) do usageError
    let value ← textAt ("/proc/sys/" ++ path)
    IO.println (if hide then value else s!"{key} = {value}")
  return exitOk

abbrev SysctlApplet := AppletTag "sysctl" runSysctl

end Lutils
