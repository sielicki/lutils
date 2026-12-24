import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- Usage: lslocks [-n|--noheadings] [-p|--pid PID]. List held locks from /proc/locks. -/
def runLslocks : Applet := linuxApplet "lslocks [-n|--noheadings] [-p|--pid PID]" fun args => do
  let mut rest := args
  let mut headings := true
  let mut selected : Option String := none
  repeat
    match rest with
    | [] => break
    | "-n" :: tail | "--noheadings" :: tail =>
        headings := false
        rest := tail
    | "-p" :: pid :: tail | "--pid" :: pid :: tail =>
        if selected.isSome then usageError
        selected := some (toString (← number pid))
        rest := tail
    | _ => usageError
  if headings then IO.println "PID TYPE MODE DEVICE:INODE START END"
  for line in ← rows "/proc/locks" do
    let _ :: kind :: _ :: mode :: pid :: inode :: start :: stop :: _ := wordsOf line | continue
    if kind == "->" || (selected.isSome && selected != some pid) then continue
    IO.println s!"{pid} {kind} {mode} {inode} {start} {stop}"
  return exitOk

abbrev LslocksApplet := AppletTag "lslocks" runLslocks

end Lutils
