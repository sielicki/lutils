import Lutils.Shared.Linux

namespace Lutils

open Linux

def runLsipc : Applet := linuxApplet "lsipc [-m|-q|-s]" fun args => do
  let tables ← match args with
    | ["-m"] | ["--shmems"] => pure ["shm"]
    | ["-q"] | ["--queues"] => pure ["msg"]
    | ["-s"] | ["--semaphores"] => pure ["sem"]
    | [] => pure ["shm", "msg", "sem"]
    | _ => usageError
  for name in tables do
    IO.println s!"[{name}]"
    for line in ← rows ("/proc/sysvipc/" ++ name) do
      IO.println (" ".intercalate (wordsOf line))
  return exitOk

abbrev LsipcApplet := AppletTag "lsipc" runLsipc

end Lutils
