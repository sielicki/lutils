-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet

namespace Lutils
namespace KbdMode

open scoped TextApplet in
/-- Only a device can be selected. Without `-C`, probe the standard consoles. -/
def query (args : List String) : Except String (Option String) := do
  let opts ← cli% args ["-C" : required]
  unless opts.operands.isEmpty do throw "unexpected operand"
  return opts.options.lookup "-C"

/-- No argument after the terminator can select a device or request a mode. -/
theorem query_after_terminator (args : List String) :
    query ("--" :: args) =
      if args.isEmpty then .ok none else .error "unexpected operand" := by
  unfold query
  rw [TextApplet.parseArgs_after_terminator]
  cases args <;> rfl

/-- Preserve the full device name even when the kernel rejects an overlong path. -/
@[export lu_keyboard_error]
def diagnostic (tty : @& String) (opened : Bool) (reason : String) : String :=
  if opened then s!"KDGKBMODE: {reason}" else s!"can't open '{tty}': {reason}"

def report (mode : UInt32) : String :=
  let label := match mode with
    | 0 => "raw (scancode)"
    | 1 => "default (ASCII)"
    | 2 => "mediumraw (keycode)"
    | 3 => "Unicode (UTF-8)"
    | 4 => "off"
    | _ => "unknown"
  s!"The keyboard is in {label} mode"

#guard query [] = .ok none
#guard query ["-Ctty"] = .ok (some "tty")
#guard query ["-Ctty", "-C", "-u"] = .ok (some "-u")
#guard query ["-C"] = .error "missing value for -C"
#guard query ["-C", "tty", "extra"] = .error "unexpected operand"
#guard query ["--", "-C", "tty"] = .error "unexpected operand"
#guard ["-a", "-k", "-s", "-u"].all fun flag => (query ["-C", "tty", flag]).toOption.isNone
#guard diagnostic "tty" false "failed" == "can't open 'tty': failed"
#guard diagnostic "tty" true "failed" == "KDGKBMODE: failed"
#guard report 3 == "The keyboard is in Unicode (UTF-8) mode"
#guard report 0xffffffff == "The keyboard is in unknown mode"

end KbdMode

@[extern "lu_keyboard_mode"] private opaque keyboardMode (tty : @& String) : IO UInt32

private def consoleKeyboardMode : IO UInt32 := do
  for tty in ["/dev/tty", "/dev/tty0", "/dev/console"] do
    if let .ok mode ← (keyboardMode tty).toBaseIO then return mode
  throw (IO.userError "can't open console")

def runKbdMode : Applet := TextApplet.run "kbd_mode [-C TTY]" fun args => do
  let device ← IO.ofExcept (KbdMode.query args)
  let mode ← match device with
    | some tty => keyboardMode tty
    | none => consoleKeyboardMode
  IO.println (KbdMode.report mode)
  return exitOk

abbrev KbdModeApplet := AppletTag "kbd_mode" runKbdMode

end Lutils
