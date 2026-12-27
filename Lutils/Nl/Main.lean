-- SPDX-License-Identifier: Apache-2.0
/- nl utility implementation. -/
import Lutils.Shared.Regex
import Lutils.Shared.TextApplet

namespace Lutils

namespace Nl

inductive NumberFormat where
  | left | right | zero

def NumberFormat.render (fmt : NumberFormat) (width : Nat) (digits : String) : String :=
  match fmt with
  | .left => digits ++ TextApplet.spaces (width - digits.length)
  | .right => padLeft width ' ' digits
  | .zero => padLeft width '0' digits

/-- Each number field occupies the requested width or grows to fit all digits. -/
theorem NumberFormat.render_length (fmt : NumberFormat) (width : Nat) (digits : String) :
    (fmt.render width digits).length = max width digits.length := by
  by_cases h : digits.length ≥ width <;> cases fmt <;>
    simp only [NumberFormat.render, TextApplet.spaces, padLeft, h, ↓reduceIte,
      String.length_append, String.length_ofList, List.length_replicate] <;> omega

structure Options where
  shouldNumber : String → Bool := fun line => !line.isEmpty
  format : NumberFormat := .right
  width : Nat := 6
  separator : String := "\t"
  start : Nat := 1
  step : Nat := 1
  operands : List String

private def parseStyle (style : String) : Except String (String → Bool) := do
  match style with
  | "a" => return fun _ => true
  | "t" => return fun line => !line.isEmpty
  | "n" => return fun _ => false
  | _ =>
    unless style.startsWith "p" do throw "invalid numbering style"
    let re ← PosixRegex.compile (style.drop 1).copy false false
    return fun line => !(re.find line.toUTF8 0).isEmpty

private def parseFormat : String → Except String NumberFormat
  | "ln" => .ok .left
  | "rn" => .ok .right
  | "rz" => .ok .zero
  | value => .error s!"invalid line numbering format: '{value}'\nTry 'nl --help' for more information."

def parse (args : List String) : Except String Options := do
  let parsed ← TextApplet.parseArgs args [] ["-b", "--body-numbering", "-n", "--number-format",
    "-w", "--number-width", "-s", "--number-separator", "-v", "--starting-line-number",
    "-i", "--line-increment"]
  let mut opts : Options := { operands := parsed.operands }
  -- Validate each occurrence in command-line order, including overridden patterns.
  for (key, value) in parsed.options.reverse do
    match key with
    | "-b" | "--body-numbering" => opts := { opts with shouldNumber := ← parseStyle value }
    | "-n" | "--number-format" => opts := { opts with format := ← parseFormat value }
    | "-w" | "--number-width" => opts := { opts with width := ← TextApplet.parseWidth {} value }
    | "-s" | "--number-separator" => opts := { opts with separator := value }
    | "-v" | "--starting-line-number" =>
      opts := { opts with start := ← TextApplet.parseNatural value }
    | "-i" | "--line-increment" => opts := { opts with step := ← TextApplet.parseNatural value }
    | _ => throw s!"unsupported option: '{key}'"
  return opts

def numberLines (opts : Options) (number : Nat) (out : Array String) :
    List String → Nat × Array String
  | [] => (number, out)
  | line :: rest =>
    if opts.shouldNumber line then
      let label := opts.format.render opts.width (toString number) ++ opts.separator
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
#guard ((parse ["-bpalpha", "-n", "rz", "-w4", "-v9", "-s:"]).toOption.map fun opts =>
  render opts opts.start "beta\nxalpha\n\nalpha\n") == some (11, "     beta\n0009:xalpha\n     \n0010:alpha\n")
#guard ((parse ["--number-format=ln", "--body-numbering", "p^$", "-w3"]).toOption.map fun opts =>
  render opts opts.start "\nx\n") == some (2, "1  \t\n    x\n")
#guard (parse ["-bp[", "-ba"]).toOption.isNone
#guard (parse ["-nlz"]).toOption.isNone
#guard (parse ["-bx"]).toOption.isNone

end Nl

def runNl : Applet := TextApplet.run
    "nl [-b a|t|n|pBRE] [-n ln|rn|rz] [-w WIDTH] [-s SEP] [-v START] [-i STEP] [FILE]..." fun args => do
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
