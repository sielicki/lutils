-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Checksum
import Lutils.Shared.Sha3

namespace Lutils

def runSha3sum : Applet := fun prog args => do
  let (before, after) := args.span (· != "--")
  let mut rest := before
  let mut bits := "224"
  let mut inputs := #[]
  while !rest.isEmpty do
    match rest with
    | "-a" :: n :: tail =>
      bits := n
      rest := tail
    | arg :: tail =>
      if arg.startsWith "-a" then bits := (arg.drop 2).toString
      else if arg.startsWith "-" && arg != "-" && arg.toList.tail.all (fun c => "scwbt".contains c) then
        for c in arg.toList.tail do
          match c with
          | 's' => inputs := inputs.push "--status"
          | 'c' => inputs := inputs.push "-c"
          | 'w' => inputs := inputs.push "-w"
          | _ => pure () -- BusyBox ignores text and binary indicators.
      else inputs := inputs.push arg
      rest := tail
    | [] => break
  let choice : Option Sha3.Width := match bits with
    | "224" => some .sha224
    | "256" => some .sha256
    | "384" => some .sha384
    | "512" => some .sha512
    | _ => none
  let some width := choice | do
    reportError prog "expected -a 224, 256, 384 or 512"
    return exitFail
  let alg : Checksum.Algorithm := ⟨"SHA3-" ++ bits, width.bytes * 2, Sha3.digest width⟩
  Checksum.run alg prog (inputs.toList ++ after)

abbrev Sha3sumApplet := AppletTag "sha3sum" runSha3sum

end Lutils
