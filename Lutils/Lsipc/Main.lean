import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- `lsipc [--noheadings] [-m|--shmems|-q|--queues|-s|--semaphores]` lists
    System V IPC tables. `--noheadings` omits section labels and column names. -/
def runLsipc : Applet := linuxApplet "lsipc [--noheadings] [-m|-q|-s]" fun args => do
  let noHeadings := args.contains "--noheadings"
  let tables ← match args.filter (· != "--noheadings") with
    | ["-m"] | ["--shmems"] => pure ["shm"]
    | ["-q"] | ["--queues"] => pure ["msg"]
    | ["-s"] | ["--semaphores"] => pure ["sem"]
    | [] => pure ["shm", "msg", "sem"]
    | _ => usageError
  for name in tables do
    if !noHeadings then IO.println s!"[{name}]"
    let lines ← rows ("/proc/sysvipc/" ++ name)
    for line in (if noHeadings then lines.drop 1 else lines) do
      IO.println (" ".intercalate (wordsOf line))
  return exitOk

abbrev LsipcApplet := AppletTag "lsipc" runLsipc

end Lutils
