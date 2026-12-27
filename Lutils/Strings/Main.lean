-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private structure StringsState where
  offset : Nat := 0
  length : Nat := 0
  pending : ByteArray := ByteArray.empty

private def stringRuns (minimum : Nat) (label : String) (base : Nat) :
    ByteStreamTransducer StringsState Unit where
  initial := {}
  step state bytes := Id.run do
    let mut out := ByteArray.empty
    let mut pending := state.pending
    let mut count := state.length
    let mut offset := state.offset
    for byte in bytes do
      if (32 ≤ byte && byte < 127) || byte == 9 then
        count := count + 1
        if count < minimum then
          pending := pending.push byte
        else
          if count == minimum then
            out := out ++ label.toUTF8
            if base != 0 then
              let pos := String.ofList (Nat.toDigits base (offset + 1 - count))
              out := (out ++ (padLeft 7 ' ' pos.toLower).toUTF8).push 32
            out := out ++ pending
            pending := ByteArray.empty
          out := out.push byte
      else
        if count ≥ minimum then out := out.push 10
        pending := ByteArray.empty
        count := 0
      offset := offset + 1
    return (⟨offset, count, pending⟩, out)
  finish state := (if state.length ≥ minimum then "\n".toUTF8 else ByteArray.empty, ())

def runStrings : Applet := fun prog args =>
  TextApplet.run "strings [-a] [-f] [-o] [-n LEN] [-t o|d|x] [FILE]..." (fun args => do
    let opts ← TextApplet.parse args ["-a", "-f", "-o"] ["-n", "-t"]
    let minimum ← TextApplet.natural (opts.get "-n" "4")
    if minimum == 0 || minimum > 2147483647 then throw (IO.userError "length out of range")
    let base ← match opts.get "-t" (if opts.has "-o" then "o" else "") with
      | "o" => pure 8
      | "x" => pure 16
      | "d" => pure 10
      | "" => pure 0
      | _ => throw (IO.userError "invalid offset base")
    let mut status := exitOk
    for path in operandsOrStdin opts.operands do
      let name := if opts.operands.isEmpty then "{standard input}" else path
      let label := if opts.has "-f" then name ++ ": " else ""
      try
        runByteStream path .fourMiB (stringRuns minimum label base)
      catch e =>
        if isBrokenPipe e then return exitOk
        reportFileError prog path e
        status := exitFail
    return status) prog args

/-- Standalone entry point for `strings`. -/
abbrev StringsApplet := AppletTag "strings" runStrings

end Lutils
