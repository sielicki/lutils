-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def usbRoot? : List String → Option String
  | [] => some "/"
  | [flag, dir] => if flag = "--sysroot" then some dir else none
  | _ => none

/-- Only a single, separate sysroot argument can override the default. -/
private theorem usbRoot_iff (args : List String) (root : String) :
    usbRoot? args = some root ↔ (args = [] ∧ root = "/") ∨ args = ["--sysroot", root] := by
  match args with
  | [] => simp [usbRoot?, eq_comm]
  | [flag, _] => by_cases h : flag = "--sysroot" <;> simp [usbRoot?, h]
  | [_] | _ :: _ :: _ :: _ => simp [usbRoot?]

#guard usbRoot? ["--sysroot", "-"] == some "-"
#guard (usbRoot? ["--sysroot=root"]).isNone
#guard (usbRoot? ["--sysroot", "root", "extra"]).isNone

private structure UsbDevice where
  bus : String
  dev : String
  vendorId : String
  productId : String
  maker : String
  label : String

private def UsbDevice.render (d : UsbDevice) : String :=
  let bus := padLeft 3 '0' d.bus
  let dev := padLeft 3 '0' d.dev
  let vendor := padLeft 4 '0' d.vendorId.toLower
  let product := padLeft 4 '0' d.productId.toLower
  let name := if d.maker.isEmpty then d.label else d.maker ++ " " ++ d.label
  s!"Bus {bus} Device {dev}: ID {vendor}:{product} {name}"

#guard UsbDevice.render ⟨"2", "15", "ABCD", "9", "Example", "USB Hub"⟩ ==
  "Bus 002 Device 015: ID abcd:0009 Example USB Hub"
#guard UsbDevice.render ⟨"1", "1234", "A", "B", "", "Hub"⟩ ==
  "Bus 001 Device 1234: ID 000a:000b Hub"
#guard UsbDevice.render ⟨"1", "2", "3", "4", "Maker", ""⟩ ==
  "Bus 001 Device 002: ID 0003:0004 Maker "
#guard UsbDevice.render ⟨"1", "2", "3", "4", "", ""⟩ ==
  "Bus 001 Device 002: ID 0003:0004 "

private def usbLabel (dir : System.FilePath) (key : String) : IO String := do
  try textAt (dir / key).toString catch _ => pure ""

private def readUsbDevice (dir : System.FilePath) : IO UsbDevice := do
  let bus ← textAt (dir / "busnum").toString
  let dev ← textAt (dir / "devnum").toString
  let vendorId ← textAt (dir / "idVendor").toString
  let productId ← textAt (dir / "idProduct").toString
  let maker ← usbLabel dir "manufacturer"
  let label ← usbLabel dir "product"
  return { bus, dev, vendorId, productId, maker, label }

def runLsusb : Applet := linuxApplet "lsusb [--sysroot DIR]" fun args => do
  let some root := usbRoot? args | usageError
  let devices := System.FilePath.mk root / "sys/bus/usb/devices"
  for name in ← entries devices.toString do
    -- Interfaces lack a device number. Devices can also unplug during a scan.
    if let .ok device ← (readUsbDevice (devices / name)).toBaseIO then IO.println device.render
  return exitOk

abbrev LsusbApplet := AppletTag "lsusb" runLsusb

end Lutils
