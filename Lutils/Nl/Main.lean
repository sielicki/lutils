-- SPDX-License-Identifier: Apache-2.0
/- nl utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

namespace Nl

structure Options where
  shouldNumber : String → Bool
  width : Nat
  separator : String
  start : Nat
  step : Nat
  operands : List String

def parse (args : List String) : Except String Options := do
  let opts ← TextApplet.parseArgs args [] ["-b", "-w", "-s", "-v", "-i"]
  let shouldNumber : String → Bool ← match opts.get "-b" "t" with
    | "a" => pure (fun _ => true)
    | "t" => pure (fun line => !line.isEmpty)
    | "n" => pure (fun _ => false)
    | _ => throw "invalid numbering style"
  let width ← TextApplet.parseWidth opts "6"
  let start ← TextApplet.parseNatural (opts.get "-v" "1")
  let step ← TextApplet.parseNatural (opts.get "-i" "1")
  return { shouldNumber, width, separator := opts.get "-s" "\t", start, step, operands := opts.operands }

def numberLines (opts : Options) (number : Nat) (out : Array String) :
    List String → Nat × Array String
  | [] => (number, out)
  | line :: rest =>
    if opts.shouldNumber line then
      let label := padLeft opts.width ' ' (toString number) ++ opts.separator
      numberLines opts (number + opts.step) (out.push (label ++ line)) rest
    else
      let padding := TextApplet.spaces (opts.width + opts.separator.length)
      numberLines opts number (out.push (padding ++ line)) rest

/-- Every line contributes one output record. Only selected lines advance the counter. -/
theorem numberLines_counts (opts : Options) (number : Nat) (out : Array String) (lines : List String) :
    (numberLines opts number out lines).1 = number + opts.step * lines.countP opts.shouldNumber ∧
    (numberLines opts number out lines).2.size = out.size + lines.length := by
  induction lines generalizing number out with
  | nil => simp [numberLines]
  | cons line rest ih =>
    cases h : opts.shouldNumber line <;> simp [numberLines, h, ih, Nat.mul_add] <;> omega

def render (opts : Options) (number : Nat) (text : String) : Nat × String :=
  let (lines, finalNl) := linesOf text
  let (next, out) := numberLines opts number #[] lines
  (next, unlinesOf out.toList finalNl)

#guard ((parse ["-v98", "-i2", "-w2", "-s:"]).toOption.map fun opts =>
  let (next, first) := render opts opts.start "first\n\n"
  let (last, second) := render opts next " \nend"
  (last, first ++ second)) == some (104, "98:first\n   \n100: \n102:end")
#guard ((parse ["-ba", "-i0", "-w2"]).toOption.map fun opts =>
  render opts opts.start "\n \n") == some (1, " 1\t\n 1\t \n")
#guard ((parse ["-bn", "-w1", "-s | "]).toOption.map fun opts =>
  render opts opts.start "text\n") == some (1, "    text\n")
#guard (parse ["-bx"]).toOption.isNone

end Nl

def runNl : Applet := TextApplet.run "nl [-b a|t|n] [-w WIDTH] [-s SEP] [FILE]..." fun args => do
  let opts ← IO.ofExcept (Nl.parse args)
  let mut number := opts.start
  for file in operandsOrStdin opts.operands do
    let (next, text) := Nl.render opts number (← readOperandText file)
    putStr text
    number := next
  return exitOk

/-- Standalone entry point for `nl`. -/
abbrev NlApplet := AppletTag "nl" runNl

end Lutils
