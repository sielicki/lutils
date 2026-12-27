-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def scsiType (code : String) : String :=
  match code with
  | "0" => "disk"
  | "1" => "tape"
  | "2" => "printer"
  | "3" => "process"
  | "4" => "worm"
  | "6" => "scanner"
  | "7" => "optical"
  | "8" => "mediumx"
  | "9" => "comms"
  | "12" => "storage"
  | "13" => "enclosu"
  | "14" => "sim dsk"
  | "15" => "opti rd"
  | "16" => "bridge"
  | "17" => "osd"
  | "18" => "adi"
  | "30" => "wlun"
  | "31" => "no dev"
  | _ => "(" ++ code ++ ")"

private def scsiAttribute (dir : System.FilePath) (key : String) : IO String := do
  try textAt (dir / key).toString catch _ => pure ""

def runLsscsi : Applet := linuxApplet "lsscsi [--sysroot DIR]" fun args => do
  let root : System.FilePath ← match args with
    | [] => pure (System.FilePath.mk "/")
    | ["--sysroot", dir] => pure (System.FilePath.mk dir)
    | _ => usageError
  let devices := root / "sys/bus/scsi/devices"
  for address in ← entries devices.toString do
    let parts := address.splitOn ":"
    unless parts.length == 4 && parts.all (fun p => p.toNat?.isSome) do continue
    let dir := devices / address
    unless ← dir.isDir do continue
    let kind := scsiType (← scsiAttribute dir "type")
    let attrs ← ["vendor", "model", "rev"].mapM (scsiAttribute dir)
    IO.println ("\t".intercalate ([s!"[{address}]", kind] ++ attrs))
  return exitOk

abbrev LsscsiApplet := AppletTag "lsscsi" runLsscsi

end Lutils
