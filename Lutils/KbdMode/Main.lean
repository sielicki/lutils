-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_keyboard_mode"] private opaque keyboardMode (tty : @& String) : IO UInt32

private def consoleKeyboardMode : IO UInt32 := do
  for tty in ["/dev/tty", "/dev/tty0", "/dev/console"] do
    if let .ok mode ← (keyboardMode tty).toBaseIO then return mode
  throw (IO.userError "can't open console")

def runKbdMode : Applet := TextApplet.run "kbd_mode [-C TTY]" fun args => do
  let opts ← TextApplet.parse args [] ["-C"]
  unless opts.operands.isEmpty do throw (IO.userError "unexpected operand")
  let mode ← match opts.options.head? with
    | some (_, tty) => keyboardMode tty
    | none => consoleKeyboardMode
  let label := match mode with
    | 0 => "raw (scancode)"
    | 1 => "default (ASCII)"
    | 2 => "mediumraw (keycode)"
    | 3 => "Unicode (UTF-8)"
    | 4 => "off"
    | _ => "unknown"
  IO.println s!"The keyboard is in {label} mode"
  return exitOk

abbrev KbdModeApplet := AppletTag "kbd_mode" runKbdMode

end Lutils
