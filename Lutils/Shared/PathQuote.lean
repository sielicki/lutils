-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Locale

namespace Lutils

/-- GNU-style shell quoting for paths, escaping nonprinting bytes in runs. -/
def shellQuotePath (path : String) (unicode : Bool) : String := Id.run do
  let mut result := "'"
  let mut escaping := false
  let mut doubleSafe := true
  for c in path.toList do
    let n := c.toNat
    if n < 32 || (n ≥ 127 && (!unicode || n < 160)) then
      doubleSafe := false
      if !escaping then result := result ++ "'$'"
      escaping := true
      if 7 ≤ n && n ≤ 13 then
        result := result ++ "\\" ++ String.singleton ("abtnvfr".toList[n - 7]!)
      else
        for b in (String.singleton c).toUTF8 do
          let v := b.toNat
          result := result ++ s!"\\{v / 64}{v / 8 % 8}{v % 8}"
    else
      if escaping then result := result ++ "''"
      escaping := false
      if "\"$`\\!".contains c then doubleSafe := false
      if c == '\'' then result := result ++ "'\\''"
      else result := result.push c
  if doubleSafe && path.contains '\'' then return "\"" ++ path ++ "\""
  return result ++ "'"

end Lutils
