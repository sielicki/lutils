-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils.Dmesg

inductive Mode where
  | raw
  | text (hideTime : Bool)
  deriving BEq

private def timeFormat (value : String) : Except String Mode :=
  match value with
  | "notime" => .ok (.text true)
  | "ctime" | "delta" | "reltime" | "iso" => .error s!"unsupported time format: {value}"
  | _ => .error s!"unknown time format: {value}"

private def parseMode : List String → Except String Mode
  | [] => .ok (.text false)
  | ["-r"] | ["--raw"] => .ok .raw
  | ["-t"] | ["--notime"] => .ok (.text true)
  | ["--time-format", value] => timeFormat value
  | [flag] =>
    if flag.startsWith "--time-format=" then timeFormat (flag.drop "--time-format=".length).copy
    else .error "invalid arguments (see --help)"
  | _ => .error "invalid arguments (see --help)"

def parse (args : List String) : Except String (Mode × String) := do
  let (flags, path) := match args with
    | "-F" :: file :: tail | "--file" :: file :: tail => (tail, some file)
    | ["--time-format", value, "-F", file] | ["--time-format", value, "--file", file] =>
        (["--time-format", value], some file)
    | [flag, "-F", file] | [flag, "--file", file] => ([flag], some file)
    | _ => (args, none)
  let mode ← parseMode flags
  let some path := path | throw "live kernel logs unavailable, use --file FILE"
  return (mode, path)

def digits (cs : List Char) : Bool := !cs.isEmpty && cs.all Char.isDigit

def timestamp (cs : List Char) : Bool :=
  let stamp := cs.dropWhile (· == ' ')
  match stamp.splitOn '.' with
  | [whole] => digits whole
  | [whole, fraction] => digits whole && digits fraction
  | _ => false

/-- Only the first closing delimiter belongs to the header. Never split the payload. -/
private def peel (left right : Char) (valid : List Char → Bool) :
    List Char → Option (List Char)
  | [] => none
  | c :: rest =>
    if c == left then
      let inside := fun d => d != right
      match rest.dropWhile inside with
      | _ :: body => if valid (rest.takeWhile inside) then some body else none
      | [] => none
    else none

private def withoutTime (line : List Char) : List Char :=
  match peel '[' ']' timestamp line with
  | some (' ' :: body) => body
  | some body => body
  | none => line

def message (hideTime : Bool) (line : List Char) : List Char :=
  let body := (peel '<' '>' digits line).getD line
  if hideTime then withoutTime body else body

def render (hideTime : Bool) (input : String) : String :=
  let (lines, trailing) := linesOf input
  let clean := fun line : String =>
    if line.startsWith "<" || (hideTime && line.startsWith "[") then
      String.ofList (message hideTime line.toList)
    else line
  unlinesOf (lines.map clean) trailing

private theorem split_header (right : Char) (field body : List Char)
    (safe : right ∉ field) :
    (field ++ right :: body).takeWhile (· != right) = field ∧
    (field ++ right :: body).dropWhile (· != right) = right :: body := by
  induction field with
  | nil => simp
  | cons c tail ih =>
    have ne : c ≠ right := fun h => safe (List.mem_cons.mpr (.inl h.symm))
    have rest : right ∉ tail := fun h => safe (List.mem_cons.mpr (.inr h))
    simp [ne, ih rest]

private theorem peel_header (left right : Char) (valid : List Char → Bool)
    (field body : List Char) (safe : right ∉ field) (accepted : valid field = true) :
    peel left right valid (left :: (field ++ right :: body)) = some body := by
  obtain ⟨takeEq, dropEq⟩ := split_header right field body safe
  simp [peel, takeEq, dropEq, accepted]

private theorem no_gt (level : List Char) (ok : digits level = true) : '>' ∉ level := by
  intro h
  simp only [digits, Bool.and_eq_true, List.all_eq_true] at ok
  exact (by decide : Char.isDigit '>' ≠ true) (ok.2 '>' h)

/-- Priority stripping alone preserves the entire payload, including any further delimiters. -/
theorem message_priority (level body : List Char) (accepted : digits level = true) :
    message false ('<' :: (level ++ '>' :: body)) = body := by
  simp [message, peel_header '<' '>' digits level body (no_gt level accepted) accepted]

/-- Suppressing both fields removes exactly one separator, retaining any indentation. -/
theorem message_notime (level stamp body : List Char) (noBracket : ']' ∉ stamp)
    (priorityOk : digits level = true) (stampOk : timestamp stamp = true) :
    message true ('<' :: (level ++ '>' :: '[' :: (stamp ++ ']' :: ' ' :: body))) = body := by
  unfold message
  rw [peel_header '<' '>' digits level _ (no_gt level priorityOk) priorityOk]
  change withoutTime ('[' :: (stamp ++ ']' :: ' ' :: body)) = body
  simp [withoutTime, peel_header '[' ']' timestamp stamp (' ' :: body) noBracket stampOk]

#guard (parse ["--file", "log", "--raw"]).toOption == some (.raw, "log")
#guard (parse ["--time-format", "notime", "-F", "-"]).toOption == some (.text true, "-")
#guard (parse ["-r", "-t", "-F", "log"]).toOption.isNone
#guard match parse ["--time-format=bad"] with
  | .error msg => msg == "unknown time format: bad"
  | .ok _ => false
#guard render true "<6>[    0.001]  boot [ok]\n<4>[2]no space" == " boot [ok]\nno space"
#guard render false "<3>[10] error > detail\n" == "[10] error > detail\n"
#guard render true "<x>[1] a\n<6>[1.2.3] b\n[2.] c\n[3 no close" ==
  "<x>[1] a\n[1.2.3] b\n[2.] c\n[3 no close"
#guard render true "  indented\n\n" == "  indented\n\n"

end Lutils.Dmesg
