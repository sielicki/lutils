-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Glob

namespace Lutils.Tar

/-- Capture position-sensitive options when a name, pattern or list is specified. -/
structure MatchMode where
  wildcards : Option Bool := none
  anchored : Option Bool := none
  recursive : Bool := true

inductive MemberInput where
  | name (value : String)
  | pattern (pattern : String)
  | fromFile (path : String) (excluded : Bool)

structure Matcher where
  raw : String
  accepts : String → Bool

/-- An unanchored match can start at any component. A recursive match can
end at any component, even when no directory header precedes the file. -/
private def matchesPath (test : ByteArray → Bool) (recursive : Bool) (name : String) : Bool :=
  Id.run do
    -- The trailing slash on a directory header is not an empty child.
    let bytes := (name.dropEndWhile '/').copy.toUTF8
    if test bytes then return true
    if !recursive then return false
    for h : i in [:bytes.size] do
      if bytes[i] == 47 && test (bytes.extract 0 i) then
        return true
    return false

def MatchMode.compile (mode : MatchMode) (raw : String) (excluded : Bool) : Matcher :=
  let anchored := mode.anchored.getD (!excluded)
  if mode.wildcards.getD excluded then
    let pattern := Glob.compile raw
    let nested := if anchored then none else some (Glob.compile ("*/" ++ raw))
    ⟨raw, matchesPath (fun bytes =>
      pattern.matches bytes || nested.any (·.matches bytes)) mode.recursive⟩
  else if anchored && mode.recursive then
    let start := if raw.endsWith '/' then raw else raw ++ "/"
    ⟨raw, fun name => name == raw || name.startsWith start⟩
  else
    let value := raw.toUTF8
    let suffix := ("/" ++ raw).toUTF8
    ⟨raw, matchesPath (fun bytes => bytes == value ||
      (!anchored && bytes.extract (bytes.size - suffix.size) bytes.size == suffix)) mode.recursive⟩

structure Selection where
  members : List Matcher := []
  exclusions : List Matcher := []

def Selection.add (s : Selection) (mode : MatchMode) (value : String) (excluded : Bool) :
    Selection :=
  let rule := mode.compile value excluded
  if excluded then {s with exclusions := rule :: s.exclusions}
  else {s with members := rule :: s.members}

/-- Name files accept plain newline-separated names. Do not interpret options
from the file or let them redirect extraction. Exclusion lines are patterns. -/
def Selection.addFile (s : Selection) (mode : MatchMode) (data : ByteArray) (excluded : Bool) :
    Except String Selection := do
  let some text := String.fromUTF8? data | throw "invalid UTF-8 in tar file list"
  if text.contains '\x00' then throw "NUL in tar file list"
  let mut result := s
  for line in text.splitOn "\n" do
    let value := if excluded then line else line.trimAscii.copy
    if value.isEmpty then continue
    if !excluded && (value.startsWith "-" || value.contains '\\') then
      throw "expected plain member names in tar file list"
    result := result.add mode value excluded
  return result

#guard
  let rule := ({wildcards := some true} : MatchMode).compile "pkg/*" false
  !rule.accepts "pkg/" && rule.accepts "pkg/file"
#guard (({} : MatchMode).compile "cache" true).accepts "pkg/cache/item"
#guard !(({} : MatchMode).compile "cache" true).accepts "pkg/cache2/item"
#guard !(({} : MatchMode).compile "*.log" false).accepts "pkg/test.log"
#guard (({anchored := some true} : MatchMode).compile "pkg/[0-9]*" true).accepts "pkg/2.txt"
#guard !(({recursive := false} : MatchMode).compile "pkg" false).accepts "pkg/file"
#guard (Selection.addFile {} {} " -C ..\n".toUTF8 false).toOption.isNone

end Lutils.Tar
