import Lutils.Shared.Linux

namespace Lutils

open Linux

def runLslocks : Applet := linuxApplet "lslocks [-p PID]" fun args => do
  let selected ← match args with
    | [] => pure none
    | ["-p", pid] | ["--pid", pid] => pure (some (toString (← number pid)))
    | _ => usageError
  IO.println "PID TYPE MODE DEVICE:INODE START END"
  for line in ← rows "/proc/locks" do
    let _ :: kind :: _ :: mode :: pid :: inode :: start :: stop :: _ := wordsOf line | continue
    if kind == "->" || (selected.isSome && selected != some pid) then continue
    IO.println s!"{pid} {kind} {mode} {inode} {start} {stop}"
  return exitOk

abbrev LslocksApplet := AppletTag "lslocks" runLslocks

end Lutils
