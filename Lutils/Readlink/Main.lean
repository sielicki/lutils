-- SPDX-License-Identifier: Apache-2.0
import Lutils.Realpath.Main

namespace Lutils

@[extern "lu_readlink"] private opaque readLinkBytes (path : @& String) : IO ByteArray

/-- Print raw link targets by default. Canonicalization uses realpath traversal. -/
def runReadlink : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "readlink [OPTION]... FILE..." args then return code
  let (before, positional) := splitDoubleDash args
  let mut pathsRev := []
  let mut mode : Option String := none
  let mut zero := false
  for opt in before do
    match opt with
    | "-f" | "--canonicalize" => mode := some "-f"
    | "-e" | "--canonicalize-existing" => mode := some "-e"
    | "-m" | "--canonicalize-missing" => mode := some "-m"
    | "-z" | "--zero" => zero := true
    | _ =>
        if opt.startsWith "-" && opt != "-" then
          reportError prog s!"unsupported option '{opt}'"
          return exitFail
        pathsRev := opt :: pathsRev
  let paths := pathsRev.reverse ++ positional
  if paths.isEmpty then
    reportError prog "missing operand"
    return exitFail
  if let some option := mode then
    let flags := if option == "-f" then [] else [option]
    return ← runRealpath prog (flags ++ (if zero then ["-z"] else []) ++ ["--"] ++ paths)
  let mut status := exitOk
  for path in paths do
    match ← (readLinkBytes path).toBaseIO with
    | .error _ => status := exitFail
    | .ok bytes =>
        try
          writeStdout (bytes.push (if zero then 0 else 10))
        catch e =>
          if !isBrokenPipe e then reportError prog (describeError e)
          return exitFail
  return status

/-- Standalone entry point for `readlink`. -/
abbrev ReadlinkApplet := AppletTag "readlink" runReadlink

end Lutils
