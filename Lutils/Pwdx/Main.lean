-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

@[extern "lu_readlink"] private opaque readCwdBytes (path : @& String) : IO ByteArray

/-- `pwdx (PID|/proc/PID)...` prints each process's working directory in operand order. -/
def runPwdx : Applet := linuxApplet "pwdx (PID|/proc/PID)..." fun args => do
  if args.isEmpty then usageError
  let mut status := exitOk
  for arg in args do
    let pid := if arg.startsWith "/proc/" then (arg.drop 6).copy else arg
    if pid.toNat?.getD 0 == 0 then
      throw (IO.userError s!"invalid process id: {arg}")
    -- The kernel's target may have a " (deleted)" suffix or contain non-UTF-8 bytes.
    match ← (readCwdBytes s!"/proc/{pid}/cwd").toBaseIO with
    | .ok path => writeStdout (s!"{arg}: ".toUTF8 ++ path.push 10)
    | .error e =>
        let reason := match e with
          -- lu_readlink returns strerror text as a user error.
          | .userError "No such file or directory" => "No such process"
          | _ => describeError e
        IO.eprintln s!"{arg}: {reason}"
        status := exitFail
  return status

abbrev PwdxApplet := AppletTag "pwdx" runPwdx

end Lutils
