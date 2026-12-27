-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Calendar

namespace Lutils

/-- A POSIX timestamp. The fraction is nonnegative even before the epoch. -/
structure UnixTime where
  seconds : Int
  nanos : Fin 1000000000
  fits : -9223372036854775808 ≤ seconds ∧ seconds ≤ 9223372036854775807

namespace UnixTime

def ofNanos? (total : Int) : Option UnixTime :=
  let s := total / 1000000000
  if h : -9223372036854775808 ≤ s ∧ s ≤ 9223372036854775807 then
    some ⟨s, ⟨(total % 1000000000).toNat, by omega⟩, h⟩
  else none

theorem ofNanos_exact (total : Int) (t : UnixTime) (h : ofNanos? total = some t) :
    t.seconds * 1000000000 + t.nanos.val = total := by
  dsimp only [ofNanos?] at h
  split at h
  · cases h
    change total / 1000000000 * 1000000000 + ((total % 1000000000).toNat : Int) = total
    omega
  · contradiction

theorem ofNanos_defined (total : Int) :
    (ofNanos? total).isSome = true ↔
    -9223372036854775808000000000 ≤ total ∧ total < 9223372036854775808000000000 := by
  dsimp only [ofNanos?]
  split <;> simp <;> omega

private def digits (cs : List Char) (width : Nat) : Option (Nat × List Char) := do
  let (part, rest) := cs.span Char.isDigit
  guard (!part.isEmpty && part.length ≤ width)
  return (← (String.ofList part).toNat?, rest)

private def fraction (cs : List Char) : Option (Nat × List Char) := do
  let '.' :: tail := cs | return (0, cs)
  let (part, rest) := tail.span Char.isDigit
  guard (!part.isEmpty && part.length ≤ 9)
  let n ← (String.ofList part).toNat?
  return (n * 10 ^ (9 - part.length), rest)

private def sign : List Char → Int × List Char
  | '-' :: rest => (-1, rest)
  | '+' :: rest => (1, rest)
  | cs => (1, cs)

private def epoch (cs : List Char) : Option UnixTime := do
  let (direction, cs) := sign cs
  let (whole, tail) := cs.span Char.isDigit
  guard (!whole.isEmpty)
  let significant := whole.dropWhile (· == '0')
  guard (significant.length ≤ 19)
  let seconds := (String.ofList significant).toNat?.getD 0
  let (ns, []) ← fraction tail | none
  ofNanos? (direction * Int.ofNat (seconds * 1000000000 + ns))

private def zone (cs : List Char) : Option Int := do
  let cs := cs.dropWhile (· == ' ')
  if cs.isEmpty || cs == ['Z'] || cs == "UTC".toList then return 0
  guard (cs.head? == some '+' || cs.head? == some '-')
  let (direction, cs) := sign cs
  let [a, b, c, d] := (match cs with
    | [a, b, ':', c, d] => [a, b, c, d]
    | xs => xs) | none
  let hour ← (String.ofList [a,b]).toNat?
  let minute ← (String.ofList [c,d]).toNat?
  guard (hour < 24 && minute < 60)
  return direction * Int.ofNat (hour * 3600 + minute * 60)

private def clock (cs : List Char) : Option (Nat × List Char) := do
  let (hour, ':' :: cs) ← digits cs 2 | none
  let (minute, ':' :: cs) ← digits cs 2 | none
  let (second, cs) ← digits cs 2
  guard (hour < 24 && minute < 60 && second < 60)
  return (hour * 3600 + minute * 60 + second, cs)

private def calendar (cs : List Char) : Option UnixTime := do
  let slash := cs.contains '/'
  let sep := if slash then '/' else '-'
  let (a, x :: cs) ← digits cs (if slash then 2 else 4) | none
  let (b, y :: cs) ← digits cs 2 | none
  let (c, cs) ← digits cs (if slash then 4 else 2)
  guard (x == sep && y == sep)
  let (year, month, day) := if slash then (c, a, b) else (a, b, c)
  if hm : 1 ≤ month ∧ month ≤ 12 then
    if hd : 1 ≤ day ∧ day ≤ 31 then
      let date ← Std.Time.PlainDate.ofYearMonthDay? (.ofNat year) (.ofNat month hm) (.ofNat day hd)
      let (time, rest) ← match cs with
        | 'T' :: tail => clock tail
        | ' ' :: tail => if tail.head?.any Char.isDigit then clock tail else some (0, cs)
        | _ => some (0, cs)
      let (ns, rest) ← fraction rest
      let offset ← zone rest
      let seconds := date.toEpochDay.toInt * 86400 + time - offset
      ofNanos? (seconds * 1000000000 + ns)
    else none
  else none

def parse (input : String) : IO UnixTime := do
  let parsed ← match input.toList with
    | ['n', 'o', 'w'] => do
      let now ← Std.Time.Timestamp.now
      pure (ofNanos? now.toNanosecondsSinceUnixEpoch.toInt)
    | '@' :: cs => pure (epoch cs)
    | cs => pure (calendar cs)
  let some t := parsed | throw (IO.userError "invalid timestamp")
  return t

end UnixTime
end Lutils
