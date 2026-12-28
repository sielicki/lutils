-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TimeUnits
import Lutils.Shared.Tftp.Options
import Lutils.Shared.Tftp.Netascii

namespace Lutils.Tftp

/-- Only the wire representation wraps at 16 bits. -/
def serial (position : Nat) : Word :=
  ⟨position % UInt16.size, Nat.mod_lt _ (by decide)⟩

/-- DATA starts at one, so both peers expect this number after `done` blocks. -/
def nextDataNumber (done : Nat) : Word := serial (done + 1)

theorem serial_periodic (i : Nat) : serial (i + 65536) = serial i := by
  apply Fin.ext
  simp [serial, UInt16.size]

theorem serial_successor_ne (i : Nat) : serial (i + 1) ≠ serial i := by
  intro h
  have same := congrArg Fin.val h
  simp [serial, UInt16.size] at same
  omega

/-- Even an exact multiple requires a final short packet, possibly empty. -/
def packetCount (size : BlockSize) (length : Nat) : Nat := length / size.val + 1

theorem last_block_bounds (size : BlockSize) (length : Nat) :
    (packetCount size length - 1) * size.val ≤ length ∧
    length < packetCount size length * size.val := by
  have pos : 0 < size.val := Nat.lt_of_lt_of_le (by decide : 0 < minBlockBytes) size.property.1
  have lo := Nat.div_mul_le_self length size.val
  have hi := Nat.mod_lt length pos
  have identity := Nat.mod_add_div length size.val
  simp only [packetCount, Nat.add_sub_cancel, Nat.add_mul, Nat.one_mul]
  rw [Nat.mul_comm size.val] at identity
  omega

/-- Index the encoded source from zero, even when the wire number wraps. -/
def blockOffset (size : BlockSize) (index : Nat) : Nat := index * size.val

def blockPayload (size : BlockSize) (source : ByteArray) (index : Nat) : ByteArray :=
  source.extract (blockOffset size index) (blockOffset size (index + 1))

theorem blockPayload_fits (size : BlockSize) (source : ByteArray) (index : Nat) :
    (blockPayload size source index).size ≤ size.val := by
  unfold blockPayload blockOffset
  rw [ByteArray.size_extract, Nat.add_mul, Nat.one_mul]
  omega

def dataAt (size : BlockSize) (source : ByteArray) (index : Nat) : Packet :=
  .data (nextDataNumber index) (blockPayload size source index)

/-- A short DATA payload signals EOF. Count wire bytes before netascii decoding. -/
def isShortBlock (size : BlockSize) (count : Nat) : Bool := decide (count < size.val)

inductive Delivery where
  | accept (final : Bool)
  | duplicate
  | ignore
  | oversized
  deriving DecidableEq, BEq

/-- Only the next expected block may be delivered. Duplicates get another
ACK without a second write. Block zero before any DATA is not a duplicate. -/
def classify (size : BlockSize) (done : Nat) (number : Word) (count : Nat) : Delivery :=
  if size.val < count then .oversized
  else if number = nextDataNumber done then .accept (isShortBlock size count)
  else if 0 < done ∧ number = serial done then .duplicate
  else .ignore

theorem accept_iff (size : BlockSize) (done : Nat) (n : Word) (count : Nat) (final : Bool) :
    classify size done n count = .accept final ↔
      count ≤ size.val ∧ n = serial (done + 1) ∧ decide (count < size.val) = final := by
  unfold classify nextDataNumber isShortBlock
  split
  next h => simp [Nat.not_le_of_lt h]
  next h =>
    split
    next e => simp [e, Nat.le_of_not_gt h]
    next e => split <;> simp [e]

theorem duplicate_acked (size : BlockSize) (i count : Nat) (h : count ≤ size.val) :
    classify size (i + 1) (serial (i + 1)) count = .duplicate := by
  simp [classify, nextDataNumber, Nat.not_lt_of_ge h, Ne.symm (serial_successor_ne (i + 1))]

theorem final_short (size : BlockSize) (i count : Nat) :
    classify size i (serial (i + 1)) count = .accept true ↔ count < size.val := by
  rw [accept_iff]
  simp
  omega

theorem full_not_final (size : BlockSize) (i : Nat) :
    classify size i (serial (i + 1)) size.val = .accept false := by
  simp [classify, nextDataNumber, isShortBlock]

/-- The receiver sees EOF exactly on the last packet the sender generates,
including the empty terminator after an exact multiple of the block size. -/
theorem payload_final_iff (size : BlockSize) (source : ByteArray) (i : Nat)
    (sent : i < packetCount size source.size) :
    classify size i (nextDataNumber i) (blockPayload size source i).size = .accept true ↔
      i + 1 = packetCount size source.size := by
  have ⟨lo, hi⟩ := last_block_bounds size source.size
  rw [nextDataNumber, final_short]
  unfold blockPayload blockOffset
  rw [ByteArray.size_extract, Nat.add_mul, Nat.one_mul]
  by_cases lastPacket : i + 1 = packetCount size source.size
  · rw [← lastPacket, Nat.add_sub_cancel] at lo
    rw [← lastPacket, Nat.add_mul, Nat.one_mul] at hi
    omega
  · have earlier : i + 1 ≤ packetCount size source.size - 1 := by omega
    have fits := Nat.le_trans (Nat.mul_le_mul_right size.val earlier) lo
    rw [Nat.add_mul, Nat.one_mul] at fits
    omega

/-- Sender progress is driven by an ACK of this block only. Never resend
DATA in response to a duplicate ACK (RFC 1350, Sorcerer's Apprentice fix). -/
def acknowledges (sent : Word) : Packet → Bool
  | .ack n => n == sent
  | _ => false

theorem acknowledges_iff (sent : Word) (p : Packet) :
    acknowledges sent p = true ↔ p = .ack sent := by
  cases p <;> simp [acknowledges]

theorem old_ack_no_progress (i : Nat) :
    acknowledges (serial (i + 1)) (.ack (serial i)) = false := by
  simp [acknowledges, Ne.symm (serial_successor_ne i)]

private def invalidTransferId : UInt16 := 0

/-- The first response can use a fresh port. Once adopted, both address
and port have to match. A wrong transfer ID never changes session state. -/
def samePeer (sameHost : Bool) (locked : Option UInt16) (port : UInt16) : Bool :=
  sameHost && port != invalidTransferId && (locked.isNone || locked == some port)

theorem locked_peer_iff (host : Bool) (expected actual : UInt16) :
    samePeer host (some expected) actual = true ↔
      (host = true ∧ actual ≠ 0) ∧ expected = actual := by
  simp [samePeer, invalidTransferId]

theorem other_host_rejected (port : UInt16) (locked : Option UInt16) :
    samePeer false locked port = false := by simp [samePeer]

private def initialWaitMillis : Nat := 500
private def maxBackoffDoublings : Nat := 3

/-- Retries have a finite budget. Negotiated timeout values stay fixed.
Otherwise use exponential backoff, capped at four seconds. -/
def waitMillis (timeout : Option Seconds) (retry : Nat) : Nat :=
  match timeout with
  | some n => TimeUnits.millisPerSecond * n.val
  | none => initialWaitMillis * 2 ^ min retry maxBackoffDoublings

theorem wait_bounded (timeout : Option Seconds) (retry : Nat) :
    500 ≤ waitMillis timeout retry ∧ waitMillis timeout retry ≤ 255000 := by
  cases timeout with
  | some n =>
    have bounds := n.property
    simp only [minTimeoutSeconds, maxTimeoutSeconds] at bounds
    simp only [waitMillis, TimeUnits.millisPerSecond]
    omega
  | none =>
    simp only [waitMillis, initialWaitMillis, maxBackoffDoublings]
    have : min retry 3 = 0 ∨ min retry 3 = 1 ∨ min retry 3 = 2 ∨ min retry 3 = 3 := by omega
    rcases this with h | h | h | h <;> rw [h] <;> decide

private def maxDallyMillis : Nat := 2500

/-- Allow two initial waits for a replay of the final DATA packet, subject
to a short cap even if the peer negotiated a long timeout. -/
def dallyMillis (timeout : Option Seconds) : Nat :=
  min maxDallyMillis (2 * waitMillis timeout 0)

theorem dally_bounded (timeout : Option Seconds) :
    1000 ≤ dallyMillis timeout ∧ dallyMillis timeout ≤ 2500 := by
  have lower := (wait_bounded timeout 0).1
  unfold dallyMillis maxDallyMillis
  omega

#guard dallyMillis none == 1000
#guard dallyMillis (seconds 1) == 2000 && dallyMillis (seconds 255) == 2500

/-- A server may ignore all options and immediately use 512-byte blocks. -/
inductive Start where
  | sending (settings : Settings)
  | receiving (settings : Settings) (initial : Option ByteArray)
  | failed (fault : Fault)
  | ignore
  deriving BEq

def start (r : Request) : Packet → Start
  | .oack reply =>
    match negotiate r reply with
    | .error e => .failed e
    | .ok s => if r.direction == .write then .sending s else .receiving s none
  | .ack n => if r.direction == .write && n == 0 then .sending {} else .ignore
  | .data n b => if r.direction == .read && n == 1 then .receiving {} (some b) else .ignore
  | _ => .ignore

theorem read_fallback (name : String) (mode : Mode) (options : Fields) (b : ByteArray) :
    start ⟨.read, name, mode, options⟩ (.data 1 b) = .receiving {} (some b) := rfl

theorem write_fallback (name : String) (mode : Mode) (options : Fields) :
    start ⟨.write, name, mode, options⟩ (.ack 0) = .sending {} := rfl

#guard [0, 1, 2, 3, 4].map (waitMillis none) == [500, 1000, 2000, 4000, 4000]
#guard serial 65535 == 65535 && serial 65536 == 0 && serial 65537 == 1
#guard classify ⟨8, by decide⟩ 65535 0 8 == .accept false
#guard classify ⟨8, by decide⟩ 65536 0 8 == .duplicate
#guard classify ⟨8, by decide⟩ 0 0 0 == .ignore
#guard classify ⟨8, by decide⟩ 0 1 9 == .oversized
#guard dataAt ⟨8, by decide⟩ "123456789".toUTF8 1 == .data 2 "9".toUTF8
#guard dataAt ⟨8, by decide⟩ "12345678".toUTF8 1 == .data 2 ByteArray.empty
#guard start ⟨.read, "x", .octet, []⟩ (.oack [("blksize", "512")]) == .failed .negotiation

end Lutils.Tftp
