-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii

namespace Lutils.Xargs

def nulDelimiter : String := String.singleton Ascii.Control.nul.char

private def numericDelimiter (base : Nat) (digits : List Char) : Option String := do
  guard (!digits.isEmpty)
  let mut value := 0
  for c in digits do
    let digit := "0123456789abcdef".toList.idxOf c.toLower
    guard (digit < base)
    value := value * base + digit
    guard (value ≤ Ascii.Control.del.byte.toNat)
  return String.singleton (Char.ofNat value)

/-- Explicit delimiters bypass quote and whitespace parsing. The input and
arguments are UTF-8 strings, so a single-byte delimiter must be ASCII. -/
private def xargsDelimiter (raw : String) : Option String := do
  if raw.utf8ByteSize == 1 && raw != "\\" then return raw
  let '\\' :: rest := raw.toList | none
  if let [c] := rest then
    if c == '\\' then return "\\"
    if let some control := Ascii.Control.ofEscape? c then return String.singleton control.char
  match rest with
  | 'x' :: digits => numericDelimiter 16 digits
  | digits => numericDelimiter 8 digits

#guard ["\\a", "\\b", "\\f", "\\n", "\\r", "\\t", "\\v", "\\\\"].filterMap xargsDelimiter ==
  ["\x07", "\x08", "\x0c", "\n", "\r", "\t", "\x0b", "\\"]
#guard ["\\0", "\\177", "\\x7F"].filterMap xargsDelimiter == ["\x00", "\x7f", "\x7f"]
#guard ["\\", "\\x", "\\8", "\\200", "\\x80", "é"].all fun raw => (xargsDelimiter raw).isNone

inductive Group where
  | unlimited
  | args (count : Nat)
  | lines (count : Nat)
  | replace (marker : String)

structure Options where
  argFile : String := "-"
  delimiter : Option String := none
  eof : Option String := none
  skipEmpty : Bool := false
  verbose : Bool := false
  strict : Bool := false
  jobs : Nat := 1
  maxChars : Option Nat := none
  group : Group := .unlimited
  warnings : List String := []

inductive Request where
  | help
  | version
  | run (opts : Options) (cmd : String) (fixed : List String)

/-- Only the last grouping option applies. A redundant -n1 after -I is ignored. -/
private def setGroup (opts : Options) (group : Group) (flag : String) : Options := Id.run do
  if let .replace _ := opts.group then
    if let .args 1 := group then return opts
  let previous := match opts.group, group with
    | .args _, .args _ | .lines _, .lines _ | .replace _, .replace _ | .unlimited, _ => ""
    | .args _, _ => "--max-args"
    | .lines _, _ => "--max-lines"
    | .replace _, _ => "--replace"
  if previous.isEmpty then return { opts with group }
  let msg := s!"warning: options {previous} and {flag} are mutually exclusive, ignoring previous {previous} value"
  return { opts with group, warnings := msg :: opts.warnings }

private def positive (flag value : String) : Except String Nat := do
  let some (n + 1) := value.toNat? | throw s!"expected positive integer for {flag}"
  return n + 1

/-- Split a cluster only while parsing options. A value consumes the entire
suffix, including punctuation and further '=' signs. -/
private def expand (opt : String) : Option (List String) := do
  if opt.startsWith "--" then
    let key :: value :: more := opt.splitOn "=" | none
    let short ← match key with
      | "--arg-file" => some "-a"
      | "--delimiter" => some "-d"
      | "--eof" => some "-E"
      | "--max-args" => some "-n"
      | "--max-chars" => some "-s"
      | "--max-lines" => some "-L"
      | "--max-procs" => some "-P"
      | "--replace" => some "-I"
      | _ => none
    return [short, "=".intercalate (value :: more)]
  let '-' :: flag :: tail := opt.toList | none
  if tail.isEmpty then none
  let value := String.ofList tail
  let key := "-" ++ String.singleton flag
  match flag with
  | '0' | 'r' | 't' | 'x' => some [key, "-" ++ value]
  | 'a' | 'd' | 'E' | 'I' | 'L' | 'n' | 'P' | 's' => some [key, value]
  | _ => none

def parse (args : List String) : Except String Request := do
  let mut rest := args
  let mut opts : Options := {}
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ => return .help
    | "--version" :: _ => return .version
    | "--" :: more =>
        rest := more
        break
    | "-a" :: file :: more | "--arg-file" :: file :: more =>
        opts := { opts with argFile := file }
        rest := more
    | "-0" :: more | "--null" :: more =>
        opts := { opts with delimiter := some nulDelimiter }
        rest := more
    | "-d" :: raw :: more | "--delimiter" :: raw :: more =>
        let some sep := xargsDelimiter raw | throw "expected a single ASCII delimiter or escape"
        opts := { opts with delimiter := some sep }
        rest := more
    | "-E" :: marker :: more =>
        opts := { opts with eof := if marker.isEmpty then none else some marker }
        rest := more
    | "--eof" :: more =>
        opts := { opts with eof := none }
        rest := more
    | "-r" :: more | "--no-run-if-empty" :: more =>
        opts := { opts with skipEmpty := true }
        rest := more
    | "-t" :: more | "--verbose" :: more =>
        opts := { opts with verbose := true }
        rest := more
    | "-x" :: more | "--exit" :: more =>
        opts := { opts with strict := true }
        rest := more
    | "-P" :: count :: more | "--max-procs" :: count :: more =>
        let some n := count.toNat? | throw "expected nonnegative process count"
        opts := { opts with jobs := n }
        rest := more
    | "-s" :: count :: more | "--max-chars" :: count :: more =>
        let n ← positive "-s" count
        opts := { opts with maxChars := some n }
        rest := more
    | "-n" :: count :: more | "--max-args" :: count :: more =>
        opts := setGroup opts (.args (← positive "-n" count)) "--max-args/-n"
        rest := more
    | "-L" :: count :: more =>
        opts := setGroup opts (.lines (← positive "-L" count)) "-L"
        rest := more
    | "--max-lines" :: more =>
        opts := setGroup opts (.lines 1) "--max-lines/-l"
        rest := more
    | "--replace" :: more =>
        opts := setGroup opts (.replace "{}") "--replace/-I/-i"
        rest := more
    | "-I" :: marker :: more =>
        if marker.isEmpty then throw "empty replacement string"
        opts := setGroup opts (.replace marker) "--replace/-I/-i"
        rest := more
    | opt :: more =>
        if let some flags := expand opt then
          rest := flags ++ more
          continue
        if opt.startsWith "-" then throw s!"unsupported option '{opt}'"
        break
    | [] => break
  return .run opts (rest.headD "") (rest.drop 1)

#guard match parse ["-rtL2", "--arg-file=a=b", "--", "echo", "-s"] with
  | .ok (.run { skipEmpty := true, verbose := true, group := .lines 2, argFile := "a=b", .. }
      "echo" ["-s"]) => true
  | _ => false
#guard (parse ["-s0"]).toOption.isNone
#guard (parse ["-L", "0"]).toOption.isNone

end Lutils.Xargs
