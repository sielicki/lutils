import Lutils.Shared.Common

namespace Lutils.Posix

@[extern "lu_identity"] opaque identity (field : @& String) : IO String

/-- Centralize help, version, and reporting of errors from the OS. -/
def command (usage : String) (body : List String → IO Unit) : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog usage args then return code
  try
    body args
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

def invalid {α : Type} (message : String) : IO α := throw (IO.userError message)

def fieldCommand (name field : String) : Applet :=
  command name fun args => do
    if !args.isEmpty then invalid "unexpected operand"
    IO.println (← identity field)

end Lutils.Posix
