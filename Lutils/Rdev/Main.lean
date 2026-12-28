-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FileStat
import Lutils.Shared.Linux

namespace Lutils

open Linux

namespace Rdev

def rootEntry? (line : String) : Option String :=
  match wordsOf line with
  | _ :: _ :: devno :: _ :: "/" :: _ => some devno
  | _ => none

def rootNumber? (mounts : List String) : Option String :=
  mounts.reverse.findSome? rootEntry?

private theorem skip_nonroot (ignored rest : List String)
    (h : ∀ row ∈ ignored, rootEntry? row = none) :
    (ignored ++ rest).findSome? rootEntry? = rest.findSome? rootEntry? := by
  induction ignored with
  | nil => rfl
  | cons row rows ih =>
    have head := h row (by simp)
    have tail : ∀ s ∈ rows, rootEntry? s = none := fun s hs => h s (by simp [hs])
    simpa [List.findSome?, head] using ih tail

/-- The last mount at / takes precedence regardless of earlier roots or later unrelated mounts. -/
theorem rootNumber_last (before after : List String) (row devno : String)
    (selected : rootEntry? row = some devno)
    (later : ∀ line ∈ after, rootEntry? line = none) :
    rootNumber? (before ++ row :: after) = some devno := by
  unfold rootNumber?
  rw [List.reverse_append, List.reverse_cons, List.append_assoc,
      skip_nonroot after.reverse _ (by simpa using later)]
  simp [selected]

def blockNumber? (mode : Nat) (numbers : Option (Nat × Nat)) : Option String :=
  if FileStat.kind mode = 'b' then numbers.map (fun n => s!"{n.1}:{n.2}") else none

theorem blockNumber_requires_block_mode (mode : Nat) (numbers : Option (Nat × Nat)) (devno : String)
    (h : blockNumber? mode numbers = some devno) :
    FileStat.kind mode = 'b' ∧ numbers.isSome = true := by
  unfold blockNumber? at h
  split at h
  · refine ⟨by assumption, ?_⟩
    cases numbers with
    | none => cases h
    | some => rfl
  · contradiction

#guard rootNumber? ["1 0 8:1 / / rw", "2 1 8:2 /vol / rw", "3 2 8:3 / /mnt rw"] == some "8:2"
#guard rootNumber? ["truncated", "1 0 8:1 / /mnt rw"] == none
#guard blockNumber? 0o060600 (some (8, 2)) == some "8:2"
#guard blockNumber? 0o020600 (some (8, 2)) == none
#guard blockNumber? 0o060600 none == none

end Rdev

/-- Bound the entire path under /dev, including the directory prefix. -/
private def maxDevicePathBytes : Nat := 255

-- Search in directory order. Each descent extends the path, so the
-- remaining byte budget strictly decreases.
private def rootDevice (dir : System.FilePath) (devno : String) : IO (Option String) := do
  let .ok nodes ← dir.readDir.toBaseIO | return none
  for node in nodes do
    if _short : node.path.toString.utf8ByteSize ≤ maxDevicePathBytes then
      let .ok info ← node.path.symlinkMetadata.toBaseIO | continue
      if info.type == .dir then
        if _deeper : dir.toString.utf8ByteSize < node.path.toString.utf8ByteSize then
          if let some found ← rootDevice node.path devno then return some found
      else if info.type == .other then
        let path := node.path.toString
        let .ok st ← (FileStat.read path false).toBaseIO | continue
        if Rdev.blockNumber? st.mode st.rdev == some devno then return some path
  return none
termination_by maxDevicePathBytes - dir.toString.utf8ByteSize
decreasing_by omega

def runRdev : Applet := linuxApplet "rdev" fun args => do
  unless args.isEmpty do usageError
  let .ok mounts ← (rows "/proc/self/mountinfo").toBaseIO | return exitFail
  let some devno := Rdev.rootNumber? mounts | return exitFail
  let some path ← rootDevice "/dev" devno | return exitFail
  IO.println (path ++ " /")
  return exitOk

abbrev RdevApplet := AppletTag "rdev" runRdev

end Lutils
