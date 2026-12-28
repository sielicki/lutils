-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TabStops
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
  spaces.foldl (fun col c => if c == '\t' then TabWidth.eight.next col else col + 1) column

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

-- Leave a little slack so a good sentence break can beat a completely full line.
private def preferredWidth (width : Nat) : Nat := width * 93 / 100

private def squaredGap (a b : Nat) : Nat := (max a b - min a b) ^ 2

-- Balance adjacent lines at half weight, but let the final line be short.
private def suffixCost (length target totalWords : Nat) (suffix : Plan) : Nat :=
  let imbalance := if suffix.stop < totalWords then squaredGap length suffix.length / 2 else 0
  suffix.cost + squaredGap length target + imbalance

#guard preferredWidth 75 == 69 && preferredWidth 100 == 93
#guard suffixCost 10 12 8 ⟨7, 6, 1⟩ == 13 && suffixCost 10 12 8 ⟨8, 6, 1⟩ == 5

-- Short isolated words are more conspicuous. Two extra columns temper the
-- penalty for one-letter words. All weights are in squared columns.
private def isolatedWordCost (weight : Nat) (word : Word) : Nat :=
  weight ^ 2 / (word.text.length + 2)

private def lineCost : Nat := 7 ^ 2
private def sentenceDiscount : Nat := 5 ^ 2
private def punctuationDiscount : Nat := 4 ^ 2
private def firstWordWeight : Nat := 20
private def lastWordWeight : Nat := 15

/-- Score breaks in squared columns. Prefer sentence boundaries and avoid
stranding a sentence's first or last word on a different line. -/
private def breakCost (items : Array Word) (i : Nat) : Nat :=
  let prev := items[i - 1]!
  let next := items[i]!
  let cost :=
    if prev.sentence then lineCost - sentenceDiscount
    else if prev.text.toList.getLast?.any isAsciiPunctuation then lineCost - punctuationDiscount
    else if i > 1 && items[i - 2]!.sentence then lineCost + isolatedWordCost firstWordWeight prev
    else lineCost
  if i + 1 == items.size || next.sentence then cost + isolatedWordCost lastWordWeight next
  else cost
where
  isAsciiPunctuation (c : Char) := c.utf8Size == 1 && !c.isAlphanum

/-- Plan each suffix once, from the end. A single word always fits, even if
it exceeds the width. Leave the final line free to be short. -/
private def plan (width first other : Nat) (items : Array Word) : Array Plan := Id.run do
  let target := preferredWidth width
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
      let cost := match plans[stop]? with
        | some suffix => suffixCost col target items.size suffix
        | none => 0
      if best.stop == 0 || cost < best.cost then best := ⟨stop, col, cost⟩
      col := col + word.gap
    plans := plans.set! i { best with cost := best.cost + cost }
  return plans

private def stopAtOrBefore (target : Nat) : Nat :=
  target / TabWidth.eight.value * TabWidth.eight.value

/-- Each crossed boundary takes one tab, including a partial first interval. -/
private def stopsCrossed (column target : Nat) : Nat :=
  target / TabWidth.eight.value - column / TabWidth.eight.value

-- Keep a single space before a stop when tabbing would save no characters.
private def padding (tabs : Bool) (column count : Nat) : String :=
  let target := column + count
  let stop := stopAtOrBefore target
  if tabs && column + 1 < stop then
    String.ofList (List.replicate (stopsCrossed column target) '\t') ++
      TextApplet.spaces (target - stop)
  else TextApplet.spaces count

private theorem advance_spaces (column n : Nat) :
    advance column (List.replicate n ' ') = column + n := by
  have step (c : Nat) (rest : List Char) :
      advance c (' ' :: rest) = advance (c + 1) rest := by rfl
  induction n generalizing column with
  | zero => rfl
  | succ n ih => rw [List.replicate_succ, step, ih]; omega

private theorem advance_tabs (column n : Nat) :
    advance column (List.replicate (n + 1) '\t') = (column / 8 + (n + 1)) * 8 := by
  have step (c : Nat) (rest : List Char) :
      advance c ('\t' :: rest) = advance ((c / 8 + 1) * 8) rest := by
    have nextStop : TabWidth.eight.next c = (c / 8 + 1) * 8 :=
      (TabWidth.eight.next_eq_mul c).trans (Nat.mul_comm _ _)
    change advance (TabWidth.eight.next c) rest = _
    rw [nextStop]
  induction n generalizing column with
  | zero => exact step column []
  | succ n ih => rw [List.replicate_succ, step, ih]; omega

/-- Tab compression preserves the exact indentation from any starting column. -/
private theorem padding_exact (tabs : Bool) (column count : Nat) :
    advance column (padding tabs column count).toList = column + count := by
  have append (c : Nat) (xs ys : List Char) :
      advance c (xs ++ ys) = advance (advance c xs) ys := by simp [advance]
  simp only [padding]
  split
  next useTabs =>
    simp only [Bool.and_eq_true, decide_eq_true_eq, stopAtOrBefore, TabWidth.eight] at useTabs
    simp only [TextApplet.spaces, String.toList_append, String.toList_ofList,
      append, advance_spaces, stopsCrossed, stopAtOrBefore, TabWidth.eight]
    cases h : (column + count) / 8 - column / 8 with
    | zero => omega
    | succ n => rw [advance_tabs]; omega
  next => simp [TextApplet.spaces, advance_spaces]

#guard padding true 7 1 == " " && padding true 6 2 == "\t"
#guard padding true 7 10 == "\t\t " && padding true 8 8 == "\t"
#guard padding false 6 2 == "  " && padding true 8 0 == ""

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
