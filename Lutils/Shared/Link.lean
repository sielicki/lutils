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

/-- Both commands accept only the standard meta flags and the option terminator. -/
def linkOperands (prog usage : String) (args : List String) :
    IO (Except UInt32 (List String)) := do
  if let some code ← handleMetaFlags prog usage args then return .error code
  let (before, positional) := splitDoubleDash args
  for arg in before do
    if arg.startsWith "--" then
      return .error (← linkUsageError prog s!"unrecognized option '{arg}'")
    if arg.startsWith "-" && arg != "-" then
      return .error (← linkUsageError prog s!"invalid option -- '{(arg.drop 1).take 1}'")
  return .ok (before ++ positional)

end Lutils
