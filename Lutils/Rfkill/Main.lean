-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

open Linux

private def radioIndex? (name : String) : Option Nat := do
  guard (name.startsWith "rfkill")
  let i ← (name.drop 6).copy.toNat?
  guard (name == s!"rfkill{i}")
  return i

private def radioState (file : System.FilePath) : IO String := do
  match ← textAt file.toString with
  | "0" => return "no"
  | "1" => return "yes"
  | _ => throw (IO.userError s!"invalid block state in {file}")

def runRfkill : Applet :=
  TextApplet.run "rfkill [--sysroot DIR] list [ID|TYPE]" fun args => do
    let opts ← TextApplet.parse args [] ["--sysroot"]
    let selector ← match opts.operands with
      | ["list"] => pure "all"
      | ["list", "wifi"] => pure "wlan"
      | ["list", "ultrawideband"] => pure "uwb"
      | ["list", value] => pure value
      | _ => usageError
    let types := ["all", "wlan", "bluetooth", "uwb", "wimax", "wwan", "gps", "fm", "nfc"]
    let index := selector.toNat?
    if index.isNone && !types.contains selector then usageError
    let base := System.FilePath.mk (opts.get "--sysroot" "/") / "sys/class/rfkill"
    let ids := (← entries base.toString).filterMap radioIndex?
    for i in ids.mergeSort do
      if index.isSome && index != some i then continue
      let dir := base / s!"rfkill{i}"
      let kind ← textAt (dir / "type").toString
      if index.isNone && selector != "all" && selector != kind then continue
      let name ← textAt (dir / "name").toString
      let soft ← radioState (dir / "soft")
      let hard ← radioState (dir / "hard")
      IO.println s!"{i}: {name}: {kind}\n\tSoft blocked: {soft}\n\tHard blocked: {hard}"
    return exitOk

abbrev RfkillApplet := AppletTag "rfkill" runRfkill

end Lutils
