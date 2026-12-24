import Lutils.Shared.Linux
import Lutils.Sleep.Main

namespace Lutils

open Linux

def runWatch : Applet := linuxApplet "watch [-x] [-t] [-n SECONDS] [--count N] COMMAND [ARG...]" fun args => do
  let mut rest := args
  let mut interval := 2000
  let mut limit := none
  let mut title := true
  repeat
    match rest with
    | "--" :: tail => rest := tail; break
    | "-x" :: tail | "--exec" :: tail => rest := tail
    | "-t" :: tail | "--no-title" :: tail => title := false; rest := tail
    | "-n" :: delay :: tail | "--interval" :: delay :: tail =>
        let .ok ms ← parseSleepDuration "watch" delay | return exitFail
        if ms > 4294967295 then usageError
        interval := max 100 ms
        rest := tail
    | "--count" :: n :: tail =>
        let count ← number n
        if count == 0 then usageError
        limit := some count
        rest := tail
    | arg :: _ =>
        if arg.startsWith "-" then usageError
        break
    | [] => usageError
  let cmd :: params := rest | usageError
  let mut count := 0
  repeat
    if title then putStr s!"Every {interval}ms: {cmd}\n"
    let child ← IO.Process.spawn { cmd := cmd, args := params.toArray }
    let code ← child.wait
    count := count + 1
    if limit == some count then return code
    IO.sleep interval.toUInt32

abbrev WatchApplet := AppletTag "watch" runWatch

end Lutils
