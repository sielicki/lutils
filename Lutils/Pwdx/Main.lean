import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- `pwdx (PID|/proc/PID)...` prints each process's working directory in operand order. -/
def runPwdx : Applet := linuxApplet "pwdx (PID|/proc/PID)..." fun args => do
  if args.isEmpty then usageError
  let mut status := exitOk
  for arg in args do
    let pid := if arg.startsWith "/proc/" then (arg.drop 6).copy else arg
    if pid.toNat?.getD 0 == 0 then
      throw (IO.userError s!"invalid process id: {arg}")
    match ← (IO.FS.realPath s!"/proc/{pid}/cwd").toBaseIO with
    | .ok path => IO.println s!"{arg}: {path}"
    | .error e =>
        let reason := match e with
          | .noFileOrDirectory .. => "No such process"
          | _ => describeError e
        IO.eprintln s!"{arg}: {reason}"
        status := exitFail
  return status

abbrev PwdxApplet := AppletTag "pwdx" runPwdx

end Lutils
