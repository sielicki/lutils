-- SPDX-License-Identifier: Apache-2.0

namespace Lutils.Rpm

structure Header where
  data : ByteArray
  index : Nat
  store : Nat
  stop : Nat

private def word (data : ByteArray) (pos : Nat) : Nat :=
  (data.extract pos (pos + 4)).toList.foldl (fun n b => n * 256 + b.toNat) 0

private def parseHeader (data : ByteArray) (offset : Nat) (name : String) : IO Header := do
  if offset + 16 > data.size then throw (IO.userError "truncated RPM header")
  if word data offset != 0x8eade801 then throw (IO.userError s!"invalid RPM header magic in '{name}'")
  let index := offset + 16
  let store := index + word data (offset + 8) * 16
  let stop := store + word data (offset + 12)
  if stop > data.size then throw (IO.userError "truncated RPM index or store")
  return { data, index, store, stop }

def parse (data : ByteArray) (name : String) : IO Header := do
  if data.size < 96 || (data.extract 0 4).toList != [0xed, 0xab, 0xee, 0xdb] then
    throw (IO.userError "invalid RPM lead")
  let sig ← parseHeader data 96 name
  -- Only the signature store is padded to an eight-byte boundary.
  parseHeader data ((sig.stop + 7) / 8 * 8) name

/-- Look up an index entry, checking its type and minimum storage before iterating. -/
private def Header.locate (h : Header) (tag kind width : Nat) : IO (Nat × Nat) := do
  for i in [h.index:h.store:16] do
    if word h.data i != tag then continue
    let pos := h.store + word h.data (i + 8)
    let count := word h.data (i + 12)
    if word h.data (i + 4) != kind || pos + count * width > h.stop then
      throw (IO.userError s!"bad RPM tag {tag}")
    return (pos, count)
  return (h.stop, 0)

def Header.strings (h : Header) (tag kind : Nat) : IO (Array String) := do
  let (start, count) ← h.locate tag kind 1
  let mut pos := start
  let mut values := #[]
  for _ in [:count] do
    let first := pos
    while pos < h.stop && h.data[pos]! != 0 do pos := pos + 1
    if pos >= h.stop then throw (IO.userError "unterminated RPM string")
    let some value := String.fromUTF8? (h.data.extract first pos)
      | throw (IO.userError "invalid UTF-8 RPM string")
    values := values.push value
    pos := pos + 1
  return values

def Header.stringTag (h : Header) (tag : Nat) : IO String := do
  let [value] := (← h.strings tag 6).toList | throw (IO.userError s!"expected RPM string {tag}")
  return value

def Header.numbers (h : Header) (tag : Nat) : IO (Array Nat) := do
  let (start, count) ← h.locate tag 4 4
  let mut values := #[]
  for i in [:count] do values := values.push (word h.data (start + 4 * i))
  return values

end Lutils.Rpm
