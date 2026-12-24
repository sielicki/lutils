import Lutils.Sleep.Main

namespace Lutils


/-- Poll a child process group against a monotonic deadline. -/
def runTimeout : Applet := fun prog args => do
  match args with
  | ["--help"] => helpAndExit prog "timeout DURATION COMMAND [ARG]..."
  | ["--version"] => versionAndExit prog
  | duration :: cmd :: argv =>
      let .ok ms ← parseSleepDuration prog duration | return 125
      try
        let child ← IO.Process.spawn { cmd, args := argv.toArray, setsid := true }
        if ms == 0 then return ← child.wait
        let deadline := (← IO.monoMsNow) + ms
        repeat
          if let some code ← child.tryWait then return code
          let now ← IO.monoMsNow
          if now >= deadline then break
          IO.sleep (min 10 (deadline - now)).toUInt32
        child.kill false
        discard child.wait
        return 124
      catch e =>
        reportFileError prog cmd e
        if let .noFileOrDirectory .. := e then return 127
        return 125
  | _ =>
      reportError prog "expected duration and command"
      return 125

/-- Multicall registration for `timeout`. -/
abbrev TimeoutApplet := AppletTag "timeout" runTimeout

end Lutils
