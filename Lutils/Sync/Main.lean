/- sync [[-d | --data] [--] FILE...] -/
import Lutils.Shared.Posix
import Lutils.Shared.TabColumns

namespace Lutils

open Posix

@[extern "lu_fdatasync"] private opaque syncData (path : @& String) : IO Unit

/-- GNU sync shell-quotes names, escaping nonprinting bytes in runs. -/
private def syncQuote (path : String) (unicode : Bool) : String := Id.run do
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

/-- With -d or --data, sync file data and only the metadata needed to retrieve it. -/
def runSync : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "sync [[-d | --data] [--] FILE...]" (args.take 1) then
    return code
  if args.isEmpty then
    syncAll
    return exitOk
  let (before, rest) := splitDoubleDash args
  let (flags, files) := before.partition (fun arg => arg == "-d" || arg == "--data")
  if files.any (fun p => p.startsWith "-" && p != "-") then
    reportError prog "unsupported option"
    return exitFail
  if files.isEmpty && rest.isEmpty then
    reportError prog "missing file operand"
    return exitFail
  let unicode ← tabUnicodeLocale
  let mut code := exitOk
  for path in files ++ rest do
    try
      if flags.isEmpty then syncFile path else syncData path
    catch e =>
      let name := syncQuote path unicode
      match e with
      | .otherError _ msg => reportError prog s!"error syncing {name}: {msg}"
      | _ => reportError prog s!"error opening {name}: {describeError e}"
      code := exitFail
  return code

/-- Multicall registration for `sync`. -/
abbrev SyncApplet := AppletTag "sync" runSync

end Lutils
