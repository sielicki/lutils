-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Common

namespace Lutils.Csplit

private def defaultSuffixWidth : Nat := 2

-- Cap both width and precision at the path length limit before allocating padding.
private def maxSuffixFieldSize : Nat := 4096

structure Suffix where
  before : String := ""
  after : String := ""
  conversion : Char := 'd'
  width : Nat := defaultSuffixWidth
  precision : Option Nat := none
  zero : Bool := true
  left : Bool := false
  alternate : Bool := false

/-- Read literal text up to a conversion, unescaping paired percent signs. -/
private def literal (out : String) : List Char → String × Option (List Char)
  | [] => (out, none)
  | '%' :: '%' :: rest => literal (out.push '%') rest
  | '%' :: rest => (out, some rest)
  | c :: rest => literal (out.push c) rest

/-- Check each decimal digit so even very long fields keep the accumulator bounded. -/
private def parseFieldSize (digits : List Char) : Except String Nat := do
  let mut n := 0
  for c in digits do
    n := n * 10 + (c.toNat - '0'.toNat)
    if n > maxSuffixFieldSize then throw "file name too long"
  return n

def parseSuffix (format : String) : Except String Suffix := do
  let (before, some rest) := literal "" format.toList
    | throw "missing % conversion specification in suffix"
  let (flags, rest) := rest.span (fun c => "-0#'".contains c)
  let (digits, rest) := rest.span Char.isDigit
  let width ← parseFieldSize digits
  let (precision, rest) ← match rest with
    | '.' :: tail => do
      let (places, more) := tail.span Char.isDigit
      pure (some (← parseFieldSize places), more)
    | _ => pure (none, rest)
  let conv :: tail := rest | throw "missing conversion specifier in suffix"
  unless "diuoxX".contains conv do throw s!"invalid conversion specifier in suffix: {conv}"
  let decimal := "diu".contains conv
  let invalid := if decimal then '#' else '\''
  if flags.contains invalid then throw s!"invalid flags in conversion specification: %{invalid}{conv}"
  let (after, none) := literal "" tail | throw "too many % conversion specifications in suffix"
  return {
    before := before
    after := after
    conversion := conv
    width := width
    precision := precision
    zero := flags.contains '0'
    left := flags.contains '-'
    alternate := flags.contains '#'
  }

def Suffix.render (fmt : Suffix) (index : Nat) : String :=
  let base := match fmt.conversion with
    | 'x' | 'X' => 16
    | 'o' => 8
    | _ => 10
  let raw := if index == 0 && fmt.precision == some 0 then ""
    else String.ofList (Nat.toDigits base index)
  let raw := if fmt.conversion == 'X' then raw.toUpper else raw.toLower
  let digits := padLeft (fmt.precision.getD 0) '0' raw
  let digits := if fmt.alternate && base == 8 && !digits.startsWith "0" then "0" ++ digits else digits
  let marker := if fmt.alternate && base == 16 && index != 0 then
      if fmt.conversion == 'X' then "0X" else "0x"
    else ""
  let number := marker ++ digits
  let field := if fmt.left then number ++ padLeft (fmt.width - number.length) ' ' ""
    else if fmt.zero && fmt.precision.isNone then marker ++ padLeft (fmt.width - marker.length) '0' digits
    else padLeft fmt.width ' ' number
  fmt.before ++ field ++ fmt.after

structure Options where
  file : String
  pattern : String
  stem : String
  suffix : Suffix
  quiet : Bool
  elide : Bool
  suppress : Bool

/-- Split short flags only before a value option. A prefix may itself look like a flag. -/
private def expandFlags (args : List String) : List String := Id.run do
  let mut words := #[]
  let mut value := false
  let mut positional := false
  for arg in args do
    if positional || value then
      words := words.push arg
      value := false
    else if arg.startsWith "--" || !arg.startsWith "-" || arg == "-" then
      words := words.push arg
      positional := arg == "--"
      value := ["--prefix", "--suffix-format", "--digits"].contains arg
    else
      let (flags, rest) := arg.toList.tail.span (fun c => "sqz".contains c)
      for flag in flags do words := words.push ("-".push flag)
      unless rest.isEmpty do
        words := words.push ("-" ++ String.ofList rest)
        value := rest.length == 1
  return words.toList

open scoped TextApplet in
def options (args : List String) : Except String Options := do
  let opts ← cli% (expandFlags args) ["-s", "-q", "--silent", "--quiet", "-z",
    "--elide-empty-files", "--suppress-matched", "-f" : required, "--prefix" : required,
    "-n" : required, "--digits" : required, "-b" : required, "--suffix-format" : required]
  let [file, pattern] := opts.operands | throw "expected FILE PATTERN"
  let mut stem := "xx"
  let mut format := none
  let mut width := defaultSuffixWidth
  for (key, arg) in opts.options.reverse do
    match key with
    | "-f" | "--prefix" => stem := arg
    | "-n" | "--digits" =>
      if arg.isEmpty || !arg.toList.all Char.isDigit then throw s!"invalid number: '{arg}'"
      width ← parseFieldSize arg.toList
    | _ => format := some arg
  let suffix ← match format with
    | some raw => parseSuffix raw
    | none => pure { width }
  return {
    file := file
    pattern := pattern
    stem := stem
    suffix := suffix
    quiet := ["-s", "-q", "--silent", "--quiet"].any opts.has
    elide := opts.has "-z" || opts.has "--elide-empty-files"
    suppress := opts.has "--suppress-matched"
  }

#guard ((parseSuffix "%%-%#06X.bin").toOption.map (·.render 42)) == some "%-0X002A.bin"
#guard ((parseSuffix "%-5.3i%%").toOption.map (·.render 7)) == some "007  %"
#guard ((parseSuffix "%#.0o").toOption.map (·.render 0)) == some "0"
#guard ((parseSuffix "%05.2u").toOption.map (·.render 1)) == some "   01"
#guard (parseSuffix "%d%x").toOption.isNone
#guard (parseSuffix "%4096.4096d").toOption.isSome
#guard (parseSuffix "%.4097d").toOption.isNone
#guard (parseSuffix "%999999999999d").toOption.isNone
#guard (parseSuffix "%%").toOption.isNone
#guard (options ["-szf", "-s", "--", "-file", "2"]).toOption.any fun cfg =>
  cfg.elide && cfg.quiet && cfg.stem == "-s" && cfg.file == "-file"
#guard (options ["--", "2"]).toOption.isNone

end Lutils.Csplit
