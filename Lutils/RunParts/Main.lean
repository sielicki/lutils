-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_find_access"] private opaque canRunPart (path : @& String) (mode : UInt8) : IO Bool

private def isPart (path : System.FilePath) (list : Bool) : IO Bool := do
  let .ok metaData ← path.metadata.toBaseIO | return false
  if metaData.type != .file then return false
  if list then return true
  canRunPart path.toString 1

def runRunParts : Applet := TextApplet.run
    "run-parts [--list|--test] [--reverse] [--exit-on-error] [-a ARG]... DIR" fun args => do
  let opts ← TextApplet.parse args ["--list", "--test", "--reverse", "--exit-on-error"] ["-a"]
  let [dir] := opts.operands | throw (IO.userError "expected one directory")
  let root : System.FilePath := dir
  let names := ((← root.readDir).toList.map (·.fileName)).mergeSort
  let params := (opts.options.reverse.map Prod.snd).toArray
  let mut status := exitOk
  for name in (if opts.has "--reverse" then names.reverse else names) do
    if name.startsWith "." then continue
    unless name.toList.all (fun c => c.isAlphanum || "-_.".contains c) do continue
    let path := root / name
    unless ← isPart path (opts.has "--list") do continue
    if opts.has "--list" || opts.has "--test" then
      IO.println path.toString
    else
      try
        let child ← IO.Process.spawn {cmd := path.toString, args := params}
        let code ← child.wait
        if code == 0 then continue
        reportError "run-parts" s!"{path} exited with code {code}"
      catch e =>
        reportFileError "run-parts" path.toString e
      status := exitFail
      if opts.has "--exit-on-error" then break
  return status

abbrev RunPartsApplet := AppletTag "run-parts" runRunParts

end Lutils
