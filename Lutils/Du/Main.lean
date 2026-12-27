-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Walk

namespace Lutils

@[extern "lu_du_blocks"] private opaque allocatedBlocks (path : @& String) : IO UInt64

namespace Du

inductive Mode where
  | allocated
  | apparent
  | bytes
  deriving BEq

def parseArgs (args : List String) : Except String (Mode × List String) := do
  let (before, positional) := splitDoubleDash args
  let mut mode := Mode.allocated
  let mut roots := []
  for a in before do
    match a with
    | "-b" | "--bytes" | "-sb" | "-bs" => mode := .bytes
    | "--apparent-size" => if mode != .bytes then mode := .apparent
    | "-s" | "--summarize" => pure ()
    | _ =>
        if a.startsWith "-" then throw s!"unsupported option '{a}'"
        roots := a :: roots
  let files := roots.reverse ++ positional
  return (mode, if files.isEmpty then ["."] else files)

/-- Only regular files and symlink contents contribute to apparent size. -/
def apparentBytes (kind : IO.FS.FileType) (size : Nat) : Nat :=
  match kind with
  | .file | .symlink => size
  | _ => 0

/-- Round once per root. Allocated totals count 512-byte blocks, apparent totals count bytes. -/
def Mode.display (mode : Mode) (total : Nat) : Nat :=
  match mode with
  | .allocated => (total + 1) / 2
  | .apparent => (total + 1023) / 1024
  | .bytes => total

/-- The displayed count is the least number of output units covering the total. -/
theorem Mode.display_le_iff (mode : Mode) (total limit : Nat) :
    mode.display total ≤ limit ↔
      match mode with
      | .allocated => total * 512 ≤ limit * 1024
      | .apparent => total ≤ limit * 1024
      | .bytes => total ≤ limit := by
  cases mode <;> simp [Mode.display] <;> omega

#guard (parseArgs ["-s"]).toOption == some (.allocated, ["."])
#guard (parseArgs ["--apparent-size", "tree"]).toOption == some (.apparent, ["tree"])
#guard (parseArgs ["first", "-sb", "--apparent-size", "--", "-b"]).toOption ==
  some (.bytes, ["first", "-b"])
#guard (parseArgs ["--apparent-size", "--bytes"]).toOption == some (.bytes, ["."])
#guard (parseArgs ["-x"]).toOption.isNone
#guard [0, 1, 2, 3].map Mode.allocated.display == [0, 1, 1, 2]
#guard [0, 1023, 1024, 1025].map Mode.apparent.display == [0, 1, 1, 2]
#guard Mode.apparent.display (apparentBytes .file 511 + apparentBytes .symlink 513) == 1
#guard Mode.bytes.display (apparentBytes .dir 4096 + apparentBytes .file 7) == 7

end Du

/-- Sum allocated space by default, or apparent sizes on request. -/
def runDu : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "du [-b] [-s] [--apparent-size] [FILE]..." args then return code
  let (mode, files) ← match Du.parseArgs args with
    | .ok parsed => pure parsed
    | .error msg =>
        reportError prog msg
        return exitFail
  let mut status := exitOk
  for root in files do
    try
      let total ← IO.mkRef 0
      walkEntries root fun path md => do
        let size ← match mode with
          | .allocated => UInt64.toNat <$> allocatedBlocks path.toString
          | _ => pure (Du.apparentBytes md.type md.byteSize.toNat)
        total.modify (· + size)
      let n ← total.get
      IO.println s!"{mode.display n}\t{root}"
    catch e =>
      reportFileError prog root e
      status := exitFail
  return status

/-- Standalone entry point for `du`. -/
abbrev DuApplet := AppletTag "du" runDu

end Lutils
