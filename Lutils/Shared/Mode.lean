-- SPDX-License-Identifier: Apache-2.0
/- Numeric and symbolic file permissions. -/
import Lutils.Shared.Posix

namespace Lutils.Mode

open Posix

/-- Apply clauses in order. An omitted class respects the process umask. -/
def evaluate (raw : String) (old mask : Nat) (directory : Bool) : IO Nat := do
  if raw.isEmpty then invalid "empty mode"
  if raw.toList.all Char.isDigit then
    let mut bits := 0
    for digit in raw.toList do
      if digit > '7' then invalid "invalid octal mode"
      bits := bits * 8 + (digit.toNat - '0'.toNat)
      if bits > 0o7777 then invalid "mode out of range"
    if directory && raw.length <= 4 then bits := bits ||| (old &&& 0o6000)
    return bits
  let mut mode := old
  for clause in raw.splitOn "," do
    let (who, actions) := clause.toList.span (fun c => "ugoa".toList.contains c)
    if actions.isEmpty then invalid "expected mode action"
    let mut scope := 0
    if who.isEmpty || who.contains 'a' then scope := 0o7777
    if who.contains 'u' then scope := scope ||| 0o4700
    if who.contains 'g' then scope := scope ||| 0o2070
    if who.contains 'o' then scope := scope ||| 0o1007
    let mut rest := actions
    while !rest.isEmpty do
      let action :: more := rest | break
      unless "+-=".toList.contains action do invalid "invalid mode action"
      let (perms, later) := more.span (fun c => !"+-=".toList.contains c)
      rest := later
      let mut bits := 0
      for c in perms do
        match c with
        | 'r' => bits := bits ||| 0o444
        | 'w' => bits := bits ||| 0o222
        | 'x' => bits := bits ||| 0o111
        | 'X' => if directory || mode &&& 0o111 != 0 then bits := bits ||| 0o111
        | 't' => bits := bits ||| 0o1000
        | 's' => bits := bits ||| 0o6000
        | 'u' | 'g' | 'o' =>
            if perms.length != 1 then invalid "invalid permission copy"
            let shift := if c == 'u' then 6 else if c == 'g' then 3 else 0
            bits := ((mode >>> shift) &&& 7) * 0o111
        | _ => invalid "invalid symbolic mode"
      bits := bits &&& scope
      if who.isEmpty then bits := bits &&& (0o7777 ^^^ mask)
      if action == '=' then
        let keep := if directory && !perms.contains 's' then 0o6000 else 0
        mode := mode &&& ((0o7777 ^^^ scope) ||| keep)
      if action == '-' then mode := mode &&& (0o7777 ^^^ bits)
      else mode := mode ||| bits
  return mode

end Lutils.Mode
