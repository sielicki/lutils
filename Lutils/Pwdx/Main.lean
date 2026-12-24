import Lutils.Shared.Linux

namespace Lutils

open Linux

def runPwdx : Applet := linuxApplet "pwdx PID..." fun args => do
  if args.isEmpty then usageError
  let mut status := exitOk
  for arg in args do
    let id ← number arg
    match ← (IO.FS.realPath s!"/proc/{id}/cwd").toBaseIO with
    | .ok path => IO.println s!"{id}: {path}"
    | .error e =>
        IO.eprintln s!"{id}: {describeError e}"
        status := exitFail
  return status

abbrev PwdxApplet := AppletTag "pwdx" runPwdx

end Lutils
