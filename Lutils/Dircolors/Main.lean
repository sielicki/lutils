-- SPDX-License-Identifier: Apache-2.0
/- dircolors utility implementation. -/
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet

namespace Lutils

private def colorDefaults :=
  "COLORTERM ?*\nTERM *color*\nTERM linux\nTERM xterm*\nTERM screen*\nTERM tmux*\nTERM rxvt*\n" ++
  "DIR 01;34\nLINK 01;36\nFIFO 40;33\nSOCK 01;35\nEXEC 01;32\n"

namespace Dircolors

inductive Command where
  | database
  | assignment (csh : Bool) (file : Option String)
  deriving BEq

open scoped TextApplet in
def parse (args : List String) : Except String Command := do
  let opts ← cli% args ["-p", "--print-database", "-b", "-c", "--sh", "--csh"]
  if opts.has "-p" || opts.has "--print-database" then return .database
  let csh := opts.has "-c" || opts.has "--csh"
  match opts.operands with
  | [] => return .assignment csh none
  | [file] => return .assignment csh (some file)
  | _ => throw "extra operand"

/-- Match * and ? without recursive backtracking. Each row records which
nonempty prefixes match. The empty prefix matches only a run of stars. -/
private def matchesTerminal (pattern name : String) : Bool := Id.run do
  if !pattern.contains '*' && !pattern.contains '?' then return pattern == name
  let chars := name.toList
  let mut empty := true
  let mut row := Array.replicate chars.length false
  for p in pattern.toList do
    let mut diagonal := empty
    empty := p == '*' && empty
    let mut left := empty
    let mut next := #[]
    for c in chars, above in row do
      left := if p == '*' then above || left else diagonal && (p == '?' || p == c)
      diagonal := above
      next := next.push left
    row := next
  return row.back?.getD empty

private def colorKey (s : String) : Option String :=
  match s with
  | "DIR" => some "di"
  | "LINK" => some "ln"
  | "FIFO" => some "pi"
  | "SOCK" => some "so"
  | "EXEC" => some "ex"
  | "NORMAL" => some "no"
  | "FILE" => some "fi"
  | "ORPHAN" => some "or"
  | _ =>
      if s.startsWith "." then some ("*" ++ s)
      else if s.startsWith "*" then some s else none

private abbrev Value := { s : String // '\'' ∉ s.toList ∧ '\n' ∉ s.toList }

private theorem field_chars (s : String) (allowed : Char → Bool)
    (valid : s.toList.all allowed = true)
    (quote : allowed '\'' ≠ true) (newline : allowed '\n' ≠ true) :
    '\'' ∉ s.toList ∧ '\n' ∉ s.toList := by
  rw [List.all_eq_true] at valid
  exact ⟨mt (valid '\'') quote, mt (valid '\n') newline⟩

private def keyChar (c : Char) := c.isAlphanum || ".*_-".toList.contains c
private def specChar (c : Char) := c.isDigit || c == ';'

private def appendRule (value : Value) (key spec : String) : Except String Value :=
  if valid : key.toList.all keyChar && spec.toList.all specChar then
    .ok ⟨value.val ++ key ++ "=" ++ spec ++ ":", by
      rw [Bool.and_eq_true] at valid
      have hk := field_chars key keyChar valid.1 (by decide) (by decide)
      have hs := field_chars spec specChar valid.2 (by decide) (by decide)
      simp +decide [value.property, hk, hs]⟩
  else .error "invalid color rule"

private def colors (source term colorTerm : String) : Except String Value := do
  let term := if term.isEmpty then "none" else term
  let mut active := true
  let mut selecting := false
  let mut value : Value := ⟨"", by decide⟩
  for line in (linesOf source).1 do
    let fields := wordsOf ((line.splitOn "#").headD "")
    if fields.isEmpty then continue
    let [kind, spec] := fields | throw "expected a keyword and color"
    -- Adjacent selectors are alternatives. A selector after a rule starts a new section.
    let keyword := kind.toUpper
    if keyword == "TERM" || keyword == "COLORTERM" then
      let name := if keyword == "TERM" then term else colorTerm
      active := (selecting && active) || matchesTerminal spec name
      selecting := true
      continue
    selecting := false
    if !active then continue
    let some key := colorKey kind | throw s!"unsupported keyword: {kind}"
    value ← appendRule value key spec
  return value

def render (csh : Bool) (source term colorTerm : String) : Except String String :=
  match colors source term colorTerm with
  | .error msg => .error msg
  | .ok value => .ok (if csh then s!"setenv LS_COLORS '{value.val}'\n"
                      else s!"LS_COLORS='{value.val}';\nexport LS_COLORS\n")

/-- No accepted rule can close the quoted value or insert another line. -/
theorem render_quoted (csh : Bool) (source term colorTerm out : String)
    (h : render csh source term colorTerm = .ok out) :
    ∃ value : String, '\'' ∉ value.toList ∧ '\n' ∉ value.toList ∧
      out = (if csh then s!"setenv LS_COLORS '{value}'\n"
             else s!"LS_COLORS='{value}';\nexport LS_COLORS\n") := by
  unfold render at h
  generalize colors source term colorTerm = result at h
  cases result with
  | error _ => contradiction
  | ok value => exact ⟨value.val, value.property.1, value.property.2, (Except.ok.inj h).symm⟩

#guard (parse ["-p", "first", "second"]).toOption == some .database
#guard (parse ["--print-database", "--bad"]).toOption.isNone
#guard (parse ["--csh", "-b", "--", "-p"]).toOption == some (.assignment true (some "-p"))
#guard (parse ["-b", "first", "second"]).toOption.isNone
#guard matchesTerminal "**" "" && !matchesTerminal "?*" ""
#guard (render false "TERM xterm*\nCOLORTERM ?*\nDIR 01;34\nTERM none\nLINK 36" "xterm" "").toOption ==
  some "LS_COLORS='di=01;34:';\nexport LS_COLORS\n"
#guard (render true "TERM *color*\nCOLORTERM ?*\n.txt 33 # comment" "dumb" "truecolor").toOption ==
  some "setenv LS_COLORS '*.txt=33:'\n"
#guard (render true "TERM linux\nUNKNOWN 0\nTERM none\nFILE 37" "" "").toOption ==
  some "setenv LS_COLORS 'fi=37:'\n"
#guard (render false ".bad' 32" "" "").toOption.isNone
#guard (render false "DIR 32'" "" "").toOption.isNone
#guard match render false "TERM linux\nDIR" "dumb" "" with
  | .error msg => msg == "expected a keyword and color"
  | _ => false

end Dircolors

def runDircolors : Applet := TextApplet.run "dircolors [-b|-c|-p] [FILE]" fun args => do
  match ← IO.ofExcept (Dircolors.parse args) with
  | .database => putStr colorDefaults
  | .assignment csh file =>
    let source ← match file with
      | none => pure colorDefaults
      | some path => readOperandText path
    let term := (← IO.getEnv "TERM").getD ""
    let colorTerm := (← IO.getEnv "COLORTERM").getD ""
    putStr (← IO.ofExcept (Dircolors.render csh source term colorTerm))
  return exitOk

/-- Standalone entry point for `dircolors`. -/
abbrev DircolorsApplet := AppletTag "dircolors" runDircolors

end Lutils
