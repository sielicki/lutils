-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private inductive SysctlOutput where
  | pairs
  | values
  | names

/-- Usage: sysctl [-n|--values|-N|--names] KEY... (read-only, individual keys). -/
def runSysctl : Applet := linuxApplet "sysctl [-n|--values|-N|--names] KEY..." fun args => do
  let (mode, keys) := match args with
    | "-n" :: rest | "--values" :: rest => (SysctlOutput.values, rest)
    | "-N" :: rest | "--names" :: rest => (SysctlOutput.names, rest)
    | _ => (SysctlOutput.pairs, args)
  if keys.isEmpty then usageError
  for key in keys do
    if key.startsWith "-" then usageError
    unless key.toList.all (fun c => c.isAlphanum || "._-/".contains c) do usageError
    let path := key.replace "." "/"
    unless (path.splitOn "/").all (fun part => !part.isEmpty) do usageError
    let file := "/proc/sys/" ++ path
    match mode with
    | .names =>
        unless (← (System.FilePath.mk file).metadata).type == .file do usageError
        IO.println (path.replace "/" ".")
    | .values => IO.println (← textAt file)
    | .pairs =>
        let value ← textAt file
        IO.println s!"{key} = {value}"
  return exitOk

abbrev SysctlApplet := AppletTag "sysctl" runSysctl

end Lutils
