-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Inflate
import Lutils.Shared.LegacySum
import Lutils.Shared.ProofGuard
import Lutils.Shared.TextApplet
import Lutils.Unzip.Archive

namespace Lutils
namespace Unzip

private def badData := "invalid ZIP data"

-- Restrict the inflater to this member. Its end marker must account for the
-- entire compressed range, without consuming a descriptor or a later header.
private def unpack (entry : Member) (payload : ByteArray) : Except String ByteArray := do
  if entry.flags &&& 0x2041 != 0 || payload.size != entry.compressed then throw badData
  match entry.method with
  | 0 => return payload
  | 8 =>
    let .ok (bytes, stop) := Compression.inflate payload 0 | throw badData
    if stop != payload.size then throw badData
    return bytes
  | _ => throw badData

def Member.contents (entry : Member) (data : ByteArray) (start : Nat) : Except String ByteArray :=
  match unpack entry (data.extract start (start + entry.compressed)) with
  | .error message => .error message
  | .ok bytes =>
    if bytes.size = entry.size ∧ LegacySum.crc32b bytes = entry.crc then .ok bytes
    else .error badData

/-- Neither test mode nor stdout can accept a member with the wrong size or CRC. -/
theorem Member.contents_valid (entry : Member) (data bytes : ByteArray) (start : Nat)
    (h : entry.contents data start = .ok bytes) :
    bytes.size = entry.size ∧ LegacySum.crc32b bytes = entry.crc := by
  unfold Member.contents at h
  split at h
  · contradiction
  · split at h
    · rename_i valid
      cases h
      exact valid
    · contradiction

#guard_proofs Member.contents_valid

#guard
  let stored : Member := ⟨"a".toUTF8, 0, 0, 0xcbf43926, 9, 9⟩
  (stored.contents "_123456789!".toUTF8 1).toOption == some "123456789".toUTF8 &&
    (stored.contents "123456788".toUTF8 0).toOption.isNone

#guard
  let empty : Member := ⟨"b".toUTF8, 0, 8, 0, 2, 0⟩
  (empty.contents (ByteArray.mk #[3, 0]) 0).toOption == some ByteArray.empty

end Unzip

/-- Only read archive members. Never create paths named by an archive. -/
def runUnzip : Applet := TextApplet.run "unzip (-p | -t) ARCHIVE [MEMBER]..." fun args => do
  let opts ← TextApplet.parse args ["-p", "-t", "-q", "-pq", "-qp", "-qt", "-tq"] []
  let print := ["-p", "-pq", "-qp"].any opts.has
  let test := ["-t", "-qt", "-tq"].any opts.has
  if print == test then throw (IO.userError "choose either -p or -t")
  let path :: names := opts.operands | throw (IO.userError "missing archive")
  let selected := names.map String.toUTF8
  let data ← readOperandBytes path
  let entries ← IO.ofExcept (Unzip.members data)
  for (entry, start) in entries do
    if selected.isEmpty || selected.contains entry.name then
      let bytes ← IO.ofExcept (entry.contents data start)
      if print then writeStdout bytes
  return exitOk

abbrev UnzipApplet := AppletTag "unzip" runUnzip

end Lutils
