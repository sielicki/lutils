-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils.Fmt

inductive Margin where
  | fill | split | crown | tagged
  deriving BEq

structure Options where
  margin : Margin := .fill
  uniform : Bool := false
  marker : String := ""

private structure Line where
  before : Nat
  indent : Nat
  body : List Char
  deriving Inhabited

private def advance (column : Nat) (spaces : List Char) : Nat :=
  spaces.foldl (fun col c => if c == '\t' then col + (8 - col % 8) else col + 1) column

/-- The prefix may be indented. Its surrounding spaces specify minimum padding. -/
private def content? (marker line : String) : Option Line := do
  let trimmed := marker.trimAscii.copy
  let required := (marker.dropWhile ' ').copy
  let (leading, rest) := line.toList.span isAsciiSpace
  let start := advance 0 leading
  guard (marker.length - required.length ≤ start)
  if trimmed.isEmpty then
    guard (!rest.isEmpty)
    return ⟨0, start, rest⟩
  guard (rest.take trimmed.length == trimmed.toList)
  let (gap, body) := (rest.drop trimmed.length).span isAsciiSpace
  let column := advance (start + trimmed.length) gap
  guard (start + required.length ≤ column && !body.isEmpty)
  return ⟨start, column, body⟩

private def joins (mode : Margin) (lines : Array Line) (line : Line) : Bool :=
  if mode == .split || lines[0]!.before != line.before then false
  else if let some second := lines[1]? then second.indent == line.indent
  else match mode with
    | .crown => true
    | .tagged => lines[0]!.indent != line.indent
    | _ => lines[0]!.indent == line.indent

/-- A single tagged line borrows the last hanging indent, if distinct. -/
private def hangingIndent (first previous : Nat) : Nat :=
  if first != previous then previous else if first == 0 then 3 else 0

private theorem hangingIndent_ne (first previous : Nat) : hangingIndent first previous ≠ first := by
  simp only [hangingIndent, bne_iff_ne, beq_iff_eq]
  split
  · omega
  · split <;> omega

private structure Word where
  text : String
  gap : Nat
  sentence : Bool
  deriving Inhabited

private def words (lines : Array Line) (uniform : Bool) : Array Word := Id.run do
  let mut result := #[]
  for line in lines do
    let mut rest := line.body
    let mut col := line.indent
    while !rest.isEmpty do
      let (chars, tail) := rest.span (fun c => !isAsciiSpace c)
      let (space, more) := tail.span isAsciiSpace
      rest := more
      let text := String.ofList chars
      let stop := col + text.length
      col := advance stop space
      let gap := col - stop
      let last := (chars.reverse.dropWhile (fun c => "])\"'".contains c)).head?
      let sentence := (gap > 1 || more.isEmpty) && last.any (fun c => ".?!".contains c)
      let after := if uniform || more.isEmpty then (if sentence then 2 else 1) else gap
      result := result.push (Word.mk text after sentence)
  return result

private structure Plan where
  stop : Nat
  length : Nat
  cost : Nat
  deriving Inhabited

private def distance (a b : Nat) : Nat := (a - b + (b - a)) ^ 2

/-- Score breaks in squared columns. Prefer sentence boundaries and avoid
stranding a sentence's first or last word on a different line. -/
private def breakCost (items : Array Word) (i : Nat) : Nat := Id.run do
  let prev := items[i - 1]!
  let next := items[i]!
  let mut cost := 49
  if prev.sentence then cost := cost - 25
  else if prev.text.toList.getLast?.any (fun c => isAsciiPunctuation c) then cost := cost - 16
  else if i > 1 && items[i - 2]!.sentence then cost := cost + 400 / (prev.text.length + 2)
  if i + 1 == items.size || next.sentence then cost := cost + 225 / (next.text.length + 2)
  return cost
where
  isAsciiPunctuation (c : Char) := c.toNat < 128 && !c.isAlphanum

/-- Plan each suffix once, from the end. A single word always fits, even if
it exceeds the width. Leave the final line free to be short. -/
private def plan (width first other : Nat) (items : Array Word) : Array Plan := Id.run do
  let target := width * 93 / 100
  let mut plans := Array.replicate items.size (Plan.mk 0 0 0)
  let mut remaining := 0
  for n in [:items.size] do
    let i := items.size - 1 - n
    let mut col := if i == 0 then first else other
    let cost := if i == 0 then 0 else breakCost items i
    remaining := items[i]!.text.length + (if n == 0 then 0 else items[i]!.gap) + remaining
    if col + remaining ≤ width then
      plans := plans.set! i ⟨items.size, col + remaining, cost⟩
      continue
    let mut best := Plan.mk 0 0 0
    for j in [i:items.size] do
      let word := items[j]!
      col := col + word.text.length
      if j > i && col > width then break
      let stop := j + 1
      let mut cost := 0
      if let some suffix := plans[stop]? then
        cost := suffix.cost + distance col target
        if suffix.stop < items.size then cost := cost + distance col suffix.length / 2
      if best.stop == 0 || cost < best.cost then best := ⟨stop, col, cost⟩
      col := col + word.gap
    plans := plans.set! i { best with cost := best.cost + cost }
  return plans

private def padding (tabs : Bool) (column count : Nat) : String :=
  let stop := (column + count) / 8 * 8
  if tabs && column + 1 < stop then
    String.ofList (List.replicate (stop / 8 - column / 8) '\t') ++
      TextApplet.spaces (column + count - stop)
  else TextApplet.spaces count

private def flush (opts : Options) (tabs : Bool) (width previous : Nat) (lines : Array Line)
    (output : String) : String × Nat := Id.run do
  let some first := lines[0]? | return (output, previous)
  let other := match lines[1]? with
    | some second => second.indent
    | none => if opts.margin == .tagged then hangingIndent first.indent previous else first.indent
  let marker := opts.marker.trimAscii.copy
  let start := padding tabs 0 first.before ++ marker
  let base := first.before + marker.length
  let items := words lines opts.uniform
  let plans := plan width first.indent other items
  let mut result := output
  let mut stop := 0
  let mut col := 0
  for word in items, i in [:items.size] do
    if i == stop then
      col := if i == 0 then first.indent else other
      result := result ++ start ++ padding tabs base (col - base)
      stop := plans[i]!.stop
    result := result ++ word.text
    col := col + word.text.length
    if i + 1 == stop then result := result.push '\n'
    else
      result := result ++ padding tabs col word.gap
      col := col + word.gap
  return (result, other)

def formatParagraphs (opts : Options) (width : Nat) (text : String) : String := Id.run do
  let (lines, endsNl) := linesOf text
  let mut pending : Array Line := #[]
  let mut output := ""
  let mut previous := 0
  let mut tabs := false
  for line in lines, i in [:lines.length] do
    let parsed := content? opts.marker line
    if !pending.isEmpty && !parsed.any (joins opts.margin pending) then
      let (out, indent) := flush opts tabs width previous pending output
      output := out
      previous := indent
      pending := #[]
    if let some item := parsed then
      tabs := tabs || line.contains '\t'
      pending := pending.push item
    else
      let blank := line.trimAscii.isEmpty
      if !blank then output := output ++ line
      if endsNl || i + 1 < lines.length then output := output.push '\n'
  return (flush opts tabs width previous pending output).1

#guard formatParagraphs { margin := .split } 30 "  one\n  two" == "  one\n  two\n"
#guard formatParagraphs { uniform := true } 30 "One.   Two!\nThree    four" ==
  "One.  Two!  Three four\n"
#guard formatParagraphs { margin := .crown } 9 "one two\n  three" == "one two\n  three\n"
#guard formatParagraphs { margin := .tagged } 20 "one\ntwo\n  three" == "one\ntwo three\n"
#guard formatParagraphs { marker := "> " } 9 "> one\n> two\nleave     alone\n" ==
  "> one two\nleave     alone\n"

end Lutils.Fmt
