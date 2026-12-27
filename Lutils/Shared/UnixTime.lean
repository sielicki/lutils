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

/-- Before the epoch, seconds still round down and the fraction is the remainder. -/
theorem ofNanos_fields (total : Int) (stamp : UnixTime) :
    ofNanos? total = some stamp ↔
      stamp.seconds = total / 1000000000 ∧ stamp.nanos.val = (total % 1000000000).toNat := by
  constructor
  · intro h
    dsimp only [ofNanos?] at h
    split at h
    · cases h
      exact ⟨rfl, rfl⟩
    · contradiction
  · obtain ⟨s, ⟨n, _⟩, fits⟩ := stamp
    dsimp only [ofNanos?]
    rintro ⟨rfl, rfl⟩
    rw [dite_eq_left fits]

theorem ofNanos_exact (total : Int) (t : UnixTime) (h : ofNanos? total = some t) :
    t.seconds * 1000000000 + t.nanos.val = total := by
  obtain ⟨hs, hn⟩ := (ofNanos_fields total t).mp h
  rw [hs, hn]
  omega

theorem ofNanos_defined (total : Int) :
    (ofNanos? total).isSome = true ↔
    -9223372036854775808000000000 ≤ total ∧ total < 9223372036854775808000000000 := by
  dsimp only [ofNanos?]
  split <;> simp <;> omega

def toNanos (stamp : UnixTime) : Int :=
  stamp.seconds * 1000000000 + stamp.nanos.val

theorem ofNanos_toNanos (stamp : UnixTime) : ofNanos? stamp.toNanos = some stamp := by
  rw [ofNanos_fields]
  unfold toNanos
  omega

/-- A normalized timestamp is the unique representation of its nanosecond count. -/
theorem toNanos_injective {a b : UnixTime} (h : a.toNanos = b.toNanos) : a = b := by
  apply Option.some.inj
  rw [← ofNanos_toNanos a, ← ofNanos_toNanos b, h]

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

inductive Source where
  | now
  | fixed (stamp : UnixTime)

/-- Parsing an explicit timestamp never consults the clock. -/
def parse (input : String) : Except String Source := do
  if input == "now" then return .now
  let parsed := match input.toList with
    | '@' :: cs => epoch cs
    | cs => calendar cs
  let some stamp := parsed | throw "invalid timestamp"
  return .fixed stamp

def Source.resolve : Source → IO UnixTime
  | .fixed stamp => pure stamp
  | .now => do
    let now ← Std.Time.Timestamp.now
    let some stamp := ofNanos? now.toNanosecondsSinceUnixEpoch.toInt
      | throw (IO.userError "invalid timestamp")
    return stamp

def resolve (input : String) : IO UnixTime := do
  (← IO.ofExcept (parse input)).resolve

private def parsedNanos (input : String) : Option Int := do
  let .fixed stamp ← (parse input).toOption | none
  return stamp.toNanos

#guard match parse "@-1.25" with
  | .ok (.fixed stamp) => stamp.seconds == (-2) && stamp.nanos.val == 750000000
  | _ => false
#guard parsedNanos "@-0.000000001" == some (-1)
#guard parsedNanos "1970-01-01T01:00:00+01:00" == some 0
#guard parsedNanos "1969-12-31T23:59:59.5Z" == some (-500000000)
#guard parsedNanos "@-9223372036854775808" == some (-9223372036854775808000000000)
#guard parsedNanos "@9223372036854775807.999999999" == some 9223372036854775807999999999
#guard (parse "@9223372036854775808").toOption.isNone
#guard (parse "@-9223372036854775808.000000001").toOption.isNone
#guard (parse "2025-02-29").toOption.isNone

end UnixTime
end Lutils
