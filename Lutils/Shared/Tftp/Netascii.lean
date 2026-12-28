-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.Tftp.Wire

namespace Lutils.Tftp

open Ascii.Control (cr lf nul)

/-- Unix text uses LF for a newline. A bare carriage return needs a NUL. -/
def netByte (b : UInt8) : List UInt8 :=
  if b = lf.byte then [cr.byte, lf.byte]
  else if b = cr.byte then [cr.byte, nul.byte]
  else [b]

/-- A pending CR can cross a DATA boundary. The accumulator is reversed
so long packets take linear time and constant call stack. -/
def localBytes (pending : Bool) (acc : List UInt8) :
    List UInt8 → Option (Bool × List UInt8)
  | [] => some (pending, acc)
  | b :: rest =>
    if pending then
      if b = lf.byte then localBytes false (lf.byte :: acc) rest
      else if b = nul.byte then localBytes false (cr.byte :: acc) rest
      else none
    else if b = cr.byte then localBytes true acc rest
    else localBytes false (b :: acc) rest

theorem netascii_roundtrip (xs acc : List UInt8) :
    localBytes false acc (xs.flatMap netByte) = some (false, xs.reverse ++ acc) := by
  induction xs generalizing acc with
  | nil => rfl
  | cons b rest ih =>
    by_cases hLf : b = lf.byte
    · subst b
      simp [List.flatMap_cons, netByte, localBytes, ih]
    by_cases hCr : b = cr.byte
    · subst b
      simp [List.flatMap_cons, netByte, localBytes, ih, hLf, show nul.byte ≠ lf.byte by decide]
    simp [List.flatMap_cons, netByte, localBytes, hLf, hCr, ih]

/-- Decoding a concatenation has the same result as carrying the CR
state and output across any split, including inside an escape. -/
theorem localBytes_append (p : Bool) (acc xs ys : List UInt8) :
    localBytes p acc (xs ++ ys) =
      (localBytes p acc xs).bind (fun s => localBytes s.1 s.2 ys) := by
  induction xs generalizing p acc with
  | nil => rfl
  | cons b rest ih =>
    rw [List.cons_append, localBytes, localBytes]
    split <;> split <;> try split
    all_goals first | exact ih _ _ | rfl

def toWire (mode : Mode) (bytes : ByteArray) : ByteArray :=
  match mode with
  | .octet => bytes
  | .netascii => ⟨(bytes.data.toList.flatMap netByte).toArray⟩

def fromWire (mode : Mode) (pending final : Bool) (bytes : ByteArray) :
    Except Fault (Bool × ByteArray) := do
  if mode == .octet then return (false, bytes)
  let some (more, rev) := localBytes pending [] bytes.data.toList | throw .illegal
  if final && more then throw .illegal
  return (more, ⟨rev.reverse.toArray⟩)

/-- A full encode/decode, including the check for an unfinished CR. -/
theorem text_roundtrip (bytes : ByteArray) :
    fromWire .netascii false true (toWire .netascii bytes) = .ok (false, bytes) := by
  simp [fromWire, toWire, netascii_roundtrip, show (Mode.netascii == Mode.octet) = false by rfl]
  rfl

#guard toWire .netascii ⟨#[65, 13, 10, 0, 255]⟩ == ByteArray.mk #[65, 13, 0, 13, 10, 0, 255]
#guard (fromWire .netascii false false ⟨#[13]⟩).toOption == some (true, ByteArray.empty)
#guard (fromWire .netascii true true ⟨#[0, 13, 10]⟩).toOption == some (false, ByteArray.mk #[13, 10])
#guard (fromWire .netascii false true ⟨#[13]⟩).toOption.isNone
#guard (fromWire .netascii true false ⟨#[65]⟩).toOption.isNone

end Lutils.Tftp
