-- SPDX-License-Identifier: Apache-2.0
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

def blockNumber? (fields : Array String) : Option String :=
  match fields[2]?, fields[6]? with
  | some mode, some numbers =>
    if mode.startsWith "b" then
      some (":".intercalate ((numbers.splitOn ",").map fun s => s.trimAscii.copy))
    else none
  | _, _ => none

theorem blockNumber_requires_block_mode (fields : Array String) (devno : String)
    (h : blockNumber? fields = some devno) :
    ∃ mode, fields[2]? = some mode ∧ mode.startsWith "b" = true := by
  unfold blockNumber? at h
  split at h
  next mode _ hmode _ =>
    split at h
    · exact ⟨mode, hmode, by assumption⟩
    · contradiction
  · contradiction

#guard rootNumber? ["1 0 8:1 / / rw", "2 1 8:2 /vol / rw", "3 2 8:3 / /mnt rw"] == some "8:2"
#guard rootNumber? ["truncated", "1 0 8:1 / /mnt rw"] == none
#guard blockNumber? #["", "", "brw-------", "", "", "", "8,  2"] == some "8:2"
#guard blockNumber? #["", "", "crw-------", "", "", "", "8,  2"] == none
#guard blockNumber? #["", "", "brw-------"] == none

end Rdev

@[extern "lu_find_listing"] private opaque deviceFields (path : @& String)
    (follow : Bool) : IO (Array String)

-- Search in directory order. Every descent extends the path within the
-- existing 255-byte limit, so the remaining byte budget strictly decreases.
private def rootDevice (dir : System.FilePath) (devno : String) : IO (Option String) := do
  let .ok nodes ← dir.readDir.toBaseIO | return none
  for node in nodes do
    if _short : node.path.toString.utf8ByteSize < 256 then
      let .ok info ← node.path.symlinkMetadata.toBaseIO | continue
      if info.type == .dir then
        if _deeper : dir.toString.utf8ByteSize < node.path.toString.utf8ByteSize then
          if let some found ← rootDevice node.path devno then return some found
      else if info.type == .other then
        let path := node.path.toString
        let .ok fields ← (deviceFields path false).toBaseIO | continue
        if Rdev.blockNumber? fields == some devno then return some path
  return none
termination_by 256 - dir.toString.utf8ByteSize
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
