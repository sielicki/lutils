-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private def ipv4? (input : String) : Option Nat := do
  let parts := input.splitOn "."
  guard (parts.length == 4)
  let mut number := 0
  for part in parts do
    guard (!part.isEmpty && part.length ≤ 3)
    let byte ← part.toNat?
    guard (byte < 256)
    number := number * 256 + byte
  return number

private def dotted (value : Nat) : String :=
  ".".intercalate ([24, 16, 8, 0].map fun shift => toString ((value >>> shift) &&& 255))

def ipv4Mask (bits : Nat) : Nat := 2 ^ 32 - 2 ^ (32 - bits)

/-- The host part of the mask spans exactly one CIDR block. -/
theorem ipv4Mask_add_blockSize (bits : Nat) :
    ipv4Mask bits + 2 ^ (32 - bits) = 2 ^ 32 :=
  Nat.sub_add_cancel (Nat.pow_le_pow_right Nat.zero_lt_two (Nat.sub_le 32 bits))

private def maskBits (mask : Nat) : Nat := Id.run do
  let mut count := 0
  for i in [:32] do count := count + ((mask >>> i) &&& 1)
  return count

private def ipSettings (names : List String) : Except String (Nat × Nat) := do
  let address :: masks := names | throw "expected an address"
  let raw :: lens := address.splitOn "/" | throw "expected an address"
  let some ip := ipv4? raw | throw s!"bad IP address: {raw}"
  let mask ← match lens, masks with
    | [], [] =>
      let first := ip >>> 24
      pure (ipv4Mask (if first < 128 then 8 else if first < 192 then 16 else 24))
    | [width], [] => do
      let some bits := width.toNat? | throw "invalid prefix"
      if bits > 32 then throw "invalid prefix"
      pure (ipv4Mask bits)
    | [], [value] => do
      let some mask := ipv4? value | throw s!"bad netmask: {value}"
      pure mask
    | _, _ => throw "use prefix or netmask, not both"
  return (ip, mask)

def runIpcalc : Applet := TextApplet.run "ipcalc [-mbnps] ADDRESS[/PREFIX] [NETMASK]" fun args => do
  let (before, after) := splitDoubleDash args
  let mut flags := ""
  let mut names := #[]
  for arg in before do
    match arg with
    | "--netmask" => flags := flags.push 'm'
    | "--broadcast" => flags := flags.push 'b'
    | "--network" => flags := flags.push 'n'
    | "--prefix" => flags := flags.push 'p'
    | "--silent" => flags := flags.push 's'
    | _ =>
      if arg.startsWith "-" then flags := flags ++ (arg.drop 1).copy
      else names := names.push arg
  let operands := names.toList ++ after
  if !(flags.toList.all (fun c => "mbnps".contains c)) ||
      !(flags.toList.any (fun c => "bnp".contains c) || (flags.contains 'm' && operands.length == 1)) then
    throw (IO.userError "expected -m, -b, -n or -p")
  let (ip, mask) ← match ipSettings operands with
    | .ok value => pure value
    | .error message =>
      if flags.contains 's' then return exitFail
      throw (IO.userError message)
  let network := ip &&& mask
  if flags.contains 'm' then IO.println s!"NETMASK={dotted mask}"
  if flags.contains 'b' then IO.println s!"BROADCAST={dotted (network + (0xffffffff - mask))}"
  if flags.contains 'n' then IO.println s!"NETWORK={dotted network}"
  if flags.contains 'p' then IO.println s!"PREFIX={maskBits mask}"
  return exitOk

abbrev IpcalcApplet := AppletTag "ipcalc" runIpcalc

end Lutils
