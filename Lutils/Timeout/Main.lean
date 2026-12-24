import Lutils.Sleep.Main

namespace Lutils

/-- `timeout [--preserve-status] DURATION COMMAND [ARG]...` sends TERM to the
child process group at the deadline. Return 124 on timeout unless asked to
preserve the command's status. -/
def runTimeout : Applet := fun prog args => do
  let (flags, rest) := args.span (· == "--preserve-status")
  let preserveStatus := !flags.isEmpty
  match rest with
  | ["--help"] => helpAndExit prog "timeout [--preserve-status] DURATION COMMAND [ARG]..."
  | ["--version"] => versionAndExit prog
  | "--" :: duration :: cmd :: argv | duration :: cmd :: argv =>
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
        let code ← child.wait
        return if preserveStatus then code else 124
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
