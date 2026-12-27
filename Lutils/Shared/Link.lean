-- SPDX-License-Identifier: Apache-2.0
/- Operand handling shared by link and unlink. -/
import Lutils.Shared.Common
import Lutils.Shared.Locale

namespace Lutils

/-- GNU usage diagnostics quote operands according to the active locale. -/
private def quoteOperand (locale value : String) : String :=
  let name := locale.toLower
  if name.contains "utf-8" || name.contains "utf8" then s!"‘{value}’" else s!"'{value}'"

#guard quoteOperand "en_US.UTF8" "a b" == "‘a b’"
#guard quoteOperand "C" "a b" == "'a b'"

def linkQuote (value : String) : IO String := do
  return quoteOperand (← ctypeLocale) value

def linkUsageError (prog message : String) : IO UInt32 := do
  reportError prog message
  IO.eprintln s!"Try '{prog} --help' for more information."
  return exitFail

inductive OperandError where
  | invalidOption (arg : String)
  | missing
  | missingAfter (arg : String)
  | extra (arg : String)

/-- Check options before arity, even if an extra operand appears first. -/
def linkOperands (args : List String) : Except OperandError (List String) :=
  let parts := splitDoubleDash args
  match parts.1.find? (fun arg => arg.startsWith "-" && arg != "-") with
  | some arg => .error (.invalidOption arg)
  | none => .ok (parts.1 ++ parts.2)

theorem linkOperands_preserve (args files : List String) (h : linkOperands args = .ok files) :
    files = (splitDoubleDash args).1 ++ (splitDoubleDash args).2 := by
  simp only [linkOperands] at h
  split at h <;> simp_all

#guard (linkOperands ["-", "--", "--", "--help"]).toOption == some ["-", "--", "--help"]
#guard match linkOperands ["a", "b", "-x", "--bad"] with
  | .error (.invalidOption "-x") => true
  | _ => false

private def OperandError.message (locale : String) : OperandError → String
  | .invalidOption arg =>
    if arg.startsWith "--" then s!"unrecognized option '{arg}'"
    else s!"invalid option -- '{(arg.drop 1).take 1}'"
  | .missing => "missing operand"
  | .missingAfter arg => s!"missing operand after {quoteOperand locale arg}"
  | .extra arg => s!"extra operand {quoteOperand locale arg}"

/-- Run an operand-only command once its arguments have the required shape. -/
def operandCommand {α : Type} (usage : String)
    (parse : List String → Except OperandError α) (action : String → α → IO UInt32) : Applet :=
  fun prog args => do
    if let some code ← handleMetaFlags prog usage args then return code
    match linkOperands args >>= parse with
    | .error err => linkUsageError prog (err.message (← ctypeLocale))
    | .ok value => action prog value

end Lutils
