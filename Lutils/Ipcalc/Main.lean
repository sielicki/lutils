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

namespace Ipcalc

def network (ip mask : Nat) : Nat := ip &&& mask

def broadcast (ip mask : Nat) : Nat := network ip mask + (0xffffffff - mask)

/-- A dotted mask need not be contiguous, but its broadcast must still fit IPv4. -/
theorem broadcast_bounds (ip mask : Nat) (h : mask ≤ 0xffffffff) :
    network ip mask ≤ broadcast ip mask ∧ broadcast ip mask ≤ 0xffffffff := by
  have hn : network ip mask ≤ mask := Nat.and_le_right
  unfold broadcast
  omega

/-- The inclusive range from network to broadcast spans one full CIDR block. -/
theorem cidr_size (ip bits : Nat) :
    broadcast ip (ipv4Mask bits) - network ip (ipv4Mask bits) + 1 = 2 ^ (32 - bits) := by
  have size : ipv4Mask bits + 2 ^ (32 - bits) = 4294967296 := ipv4Mask_add_blockSize bits
  have positive := Nat.two_pow_pos (32 - bits)
  unfold broadcast
  omega

/-- Compute the complete output before writing it. A silent input error has no diagnostic. -/
def report (args : List String) : Except (Option String) (List String) := do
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
    throw (some "expected -m, -b, -n or -p")
  let (ip, mask) ← match ipSettings operands with
    | .ok value => pure value
    | .error message => throw (if flags.contains 's' then none else some message)
  let mut lines := #[]
  if flags.contains 'm' then lines := lines.push s!"NETMASK={dotted mask}"
  if flags.contains 'b' then lines := lines.push s!"BROADCAST={dotted (broadcast ip mask)}"
  if flags.contains 'n' then lines := lines.push s!"NETWORK={dotted (network ip mask)}"
  if flags.contains 'p' then lines := lines.push s!"PREFIX={maskBits mask}"
  return lines.toList

#guard (report ["-mbnp", "192.0.2.41/27"]).toOption ==
  some ["NETMASK=255.255.255.224", "BROADCAST=192.0.2.63", "NETWORK=192.0.2.32", "PREFIX=27"]
#guard (report ["-bn", "10.1.2.3/0"]).toOption == some ["BROADCAST=255.255.255.255", "NETWORK=0.0.0.0"]
#guard match report ["-sn", "10.0.0.1/33"] with
  | .error none => true
  | _ => false

end Ipcalc

def runIpcalc : Applet := TextApplet.run "ipcalc [-mbnps] ADDRESS[/PREFIX] [NETMASK]" fun args => do
  match Ipcalc.report args with
  | .error none => return exitFail
  | .error (some message) => throw (IO.userError message)
  | .ok lines =>
    for line in lines do IO.println line
    return exitOk

abbrev IpcalcApplet := AppletTag "ipcalc" runIpcalc

end Lutils
