-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def usbLabel (dir : System.FilePath) (key : String) : IO String := do
  try textAt (dir / key).toString catch _ => pure ""

private def usbDevice (dir : System.FilePath) : IO String := do
  let bus := padLeft 3 '0' (← textAt (dir / "busnum").toString)
  let dev := padLeft 3 '0' (← textAt (dir / "devnum").toString)
  let vendor := padLeft 4 '0' (← textAt (dir / "idVendor").toString).toLower
  let product := padLeft 4 '0' (← textAt (dir / "idProduct").toString).toLower
  let maker ← usbLabel dir "manufacturer"
  let label ← usbLabel dir "product"
  let name := if maker.isEmpty then label else maker ++ " " ++ label
  return s!"Bus {bus} Device {dev}: ID {vendor}:{product} {name}"

def runLsusb : Applet := linuxApplet "lsusb [--sysroot DIR]" fun args => do
  let root : System.FilePath ← match args with
    | [] => pure (System.FilePath.mk "/")
    | ["--sysroot", dir] => pure (System.FilePath.mk dir)
    | _ => usageError
  let devices := root / "sys/bus/usb/devices"
  for name in ← entries devices.toString do
    -- Interfaces lack a device number. Devices can also unplug during a scan.
    if let .ok line ← (usbDevice (devices / name)).toBaseIO then IO.println line
  return exitOk

abbrev LsusbApplet := AppletTag "lsusb" runLsusb

end Lutils
