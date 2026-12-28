-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.Locale

namespace Lutils

/-- Escape C0, DEL and C1 even in Unicode locales. In the C locale
also escape every character above ASCII as individual UTF-8 bytes. -/
def needsShellEscape (unicode : Bool) (c : Char) : Bool :=
  let lastC1Control := '\x9f'
  c < ' ' || (Ascii.Control.del.char ≤ c && (!unicode || c ≤ lastC1Control))

-- The seven short escapes occupy consecutive codes, from BEL through CR.
private def escapeLetter? (c : Char) : Option Char := do
  guard (Ascii.Control.bel.char ≤ c && c ≤ Ascii.Control.cr.char)
  "abtnvfr".toList[c.toNat - Ascii.Control.bel.byte.toNat]?

private def octalEscape (b : UInt8) : String :=
  let n := b.toNat
  let base := 8
  s!"\\{n / (base * base)}{n / base % base}{n % base}"

/-- GNU-style shell quoting for paths, escaping nonprinting bytes in runs. -/
def shellQuotePath (path : String) (unicode : Bool) : String := Id.run do
  let mut result := "'"
  let mut escaping := false
  let mut doubleSafe := true
  for c in path.toList do
    if needsShellEscape unicode c then
      doubleSafe := false
      if !escaping then result := result ++ "'$'"
      escaping := true
      if let some letter := escapeLetter? c then
        result := (result.push '\\').push letter
      else
        for b in (String.singleton c).toUTF8 do
          result := result ++ octalEscape b
    else
      if escaping then result := result ++ "''"
      escaping := false
      if "\"$`\\!".contains c then doubleSafe := false
      if c == '\'' then result := result ++ "'\\''"
      else result := result.push c
  if doubleSafe && path.contains '\'' then return "\"" ++ path ++ "\""
  return result ++ "'"

#guard ['\x1f', ' ', '~', '\x7f', '\x80', '\x9f', '\xa0'].map (needsShellEscape true) ==
  [true, false, false, true, true, true, false]
#guard "abtnvfr".toList.all fun letter =>
  (Ascii.Control.ofEscape? letter).bind (fun ctl => escapeLetter? ctl.char) == some letter
#guard shellQuotePath "a\t\né" false == "'a'$'\\t\\n\\303\\251'"
#guard shellQuotePath "a\t\né" true == "'a'$'\\t\\n''é'"

end Lutils
