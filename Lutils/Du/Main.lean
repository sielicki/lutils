import Lutils.Shared.Walk

namespace Lutils


/-- Sum apparent sizes. The runtime has no allocated-block count. -/
def runDu : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "du [-b] [-s] [FILE]..." args then return code
  let (before, positional) := splitDoubleDash args
  let mut bytes := false
  let mut roots := []
  for a in before do
    match a with
    | "-b" | "--bytes" | "-sb" | "-bs" => bytes := true
    | "-s" | "--summarize" | "--apparent-size" => pure ()
    | _ =>
        if a.startsWith "-" then
          reportError prog s!"unsupported option '{a}'"
          return exitFail
        roots := a :: roots
  let files := roots.reverse ++ positional
  let mut status := exitOk
  for root in (if files.isEmpty then ["."] else files) do
    try
      let total ← IO.mkRef 0
      walkEntries root fun _ md => total.modify (· + md.byteSize.toNat)
      let n ← total.get
      let size := if bytes then n else (n + 1023) / 1024
      IO.println s!"{size}\t{root}"
    catch e =>
      reportFileError prog root e
      status := exitFail
  return status

/-- Multicall registration for `du`. -/
abbrev DuApplet := AppletTag "du" runDu

end Lutils
