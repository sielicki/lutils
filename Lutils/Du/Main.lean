-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Walk

namespace Lutils

@[extern "lu_du_blocks"] private opaque allocatedBlocks (path : @& String) : IO UInt64

/-- Sum allocated space by default, or apparent sizes on request. -/
def runDu : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "du [-b] [-s] [--apparent-size] [FILE]..." args then return code
  let (before, positional) := splitDoubleDash args
  let mut bytes := false
  let mut apparent := false
  let mut roots := []
  for a in before do
    match a with
    | "-b" | "--bytes" | "-sb" | "-bs" => bytes := true
    | "--apparent-size" => apparent := true
    | "-s" | "--summarize" => pure ()
    | _ =>
        if a.startsWith "-" then
          reportError prog s!"unsupported option '{a}'"
          return exitFail
        roots := a :: roots
  let files := roots.reverse ++ positional
  let useApparent := bytes || apparent
  let mut status := exitOk
  for root in (if files.isEmpty then ["."] else files) do
    try
      let total ← IO.mkRef 0
      walkEntries root fun path md => do
        -- GNU apparent size counts regular files and symlink contents only.
        if useApparent && md.type != .file && md.type != .symlink then return ()
        let size ← if useApparent then pure md.byteSize.toNat
                   else pure ((← allocatedBlocks path.toString).toNat * 512)
        total.modify (· + size)
      let n ← total.get
      let size := if bytes then n else (n + 1023) / 1024
      IO.println s!"{size}\t{root}"
    catch e =>
      reportFileError prog root e
      status := exitFail
  return status

/-- Standalone entry point for `du`. -/
abbrev DuApplet := AppletTag "du" runDu

end Lutils
