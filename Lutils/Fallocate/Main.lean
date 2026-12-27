-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_fallocate"] private opaque allocateRange
    (path : @& String) (offset length : UInt64) : IO Unit

private def allocationBytes (s : String) : IO Nat := do
  let (digits, suffix) := s.toList.span Char.isDigit
  let n ← TextApplet.natural (String.ofList digits)
  let scale : Nat ← match String.ofList suffix with
    | "" => pure 1
    | "K" | "k" | "KiB" | "kiB" => pure 1024
    | "M" | "m" | "MiB" | "miB" => pure 1048576
    | "G" | "g" | "GiB" | "giB" => pure 1073741824
    | "KB" => pure 1000
    | "MB" => pure 1000000
    | "GB" => pure 1000000000
    | _ => throw (IO.userError s!"invalid size: '{s}'")
  return n * scale

def runFallocate : Applet :=
  TextApplet.run "fallocate -l LENGTH [-o OFFSET] FILE" fun args => do
    let opts ← TextApplet.parse args [] ["-o", "-l"]
    let [path] := opts.operands | throw (IO.userError "expected one file")
    let offset ← allocationBytes (opts.get "-o" "0")
    let length ← allocationBytes (opts.get "-l" "")
    if length == 0 || offset + length > 9223372036854775807 then
      throw (IO.userError "invalid allocation range")
    try
      allocateRange path offset.toUInt64 length.toUInt64
      return exitOk
    catch e =>
      reportError "fallocate" s!"fallocate '{path}': {describeError e}"
      return exitFail

abbrev FallocateApplet := AppletTag "fallocate" runFallocate

end Lutils
