-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Tftp.Session

namespace Lutils.Tftp

/-- A lossless, ordered channel using the production sender, codec and
receiver's acceptance check. Reject any packet that fails to deliver. -/
def deliver (cfg : Settings) (src : ByteArray) (i : Nat) : Option ByteArray :=
  match decode (dataAt cfg.block src i).encode with
  | .ok pkt =>
    match Receiver.inspect { done := i } cfg pkt with
    | .take chunk => some chunk
    | _ => none
  | .error _ => none

theorem deliver_exact (cfg : Settings) (src : ByteArray) (i : Nat) :
    deliver cfg src i =
      some (src.extract (i * cfg.block.val) ((i + 1) * cfg.block.val)) := by
  have fits : (src.extract (i * cfg.block.val) ((i + 1) * cfg.block.val)).size ≤ cfg.block.val := by
    rw [ByteArray.size_extract, Nat.add_mul, Nat.one_mul]
    omega
  unfold deliver dataAt
  rw [decode_encode_data _ _ (Nat.le_trans fits cfg.block.property.2)]
  rw [ByteArray.size_extract] at fits
  simp [Receiver.inspect, classify, Nat.not_lt_of_ge fits]

/-- Receive the first n DATA packets, preserving failure at any position. -/
def reassemble (cfg : Settings) (src : ByteArray) : Nat → Option ByteArray
  | 0 => some ByteArray.empty
  | i + 1 => do
    let earlier ← reassemble cfg src i
    let chunk ← deliver cfg src i
    return earlier ++ chunk

theorem reassemble_prefix (cfg : Settings) (src : ByteArray) (n : Nat) :
    reassemble cfg src n = some (src.extract 0 (n * cfg.block.val)) := by
  induction n with
  | zero => simp [reassemble]
  | succ i ih =>
    rw [reassemble, ih, deliver_exact]
    change some (src.extract 0 (i * cfg.block.val) ++
      src.extract (i * cfg.block.val) ((i + 1) * cfg.block.val)) = _
    rw [← ByteArray.extract_eq_extract_append_extract _ (Nat.zero_le _)
      (Nat.mul_le_mul_right cfg.block.val (Nat.le_succ i))]

/-- No assumptions on content, divisibility by the block size, or the number
of 16-bit counter wraps. Transport order and successful storage are separate. -/
theorem transfer_roundtrip (cfg : Settings) (src : ByteArray) :
    reassemble cfg src (packetCount cfg.block src.size) = some src := by
  have bound := (last_block_bounds cfg.block src.size).2
  rw [reassemble_prefix]
  exact congrArg some (by
    simpa only [Nat.max_eq_left (Nat.le_of_lt bound)] using
      (ByteArray.extract_zero_max_size (a := src) (i := packetCount cfg.block src.size * cfg.block.val)))

end Lutils.Tftp
