-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

namespace Findfs

-- udev escapes unsafe bytes in the by-label directory, e.g. a space is \x20.
private def diskLabel (value : String) : String := Id.run do
  let mut result := ""
  for b in value.toUTF8 do
    let c := Char.ofNat b.toNat
    if c.isAlphanum || "#+-.:=@_".contains c then
      result := result.push c
    else
      result := result ++ "\\x" ++ hexEncode (ByteArray.mk #[b])
  return result

inductive Alias where
  | uuid (key : String)
  | label (key : String)
  deriving BEq

inductive Query where
  | device (path : String)
  | lookup (key : Alias)
  deriving BEq

def parse? (args : List String) : Option Query := do
  let [spec] := args | none
  if spec.startsWith "/dev/" then return .device spec
  if spec.startsWith "UUID=" then return .lookup (.uuid (spec.drop 5).copy.toLower)
  if spec.startsWith "LABEL=" then return .lookup (.label (diskLabel (spec.drop 6).copy))
  none

def Alias.folder : Alias → String
  | .uuid _ => "/dev/disk/by-uuid"
  | .label _ => "/dev/disk/by-label"

/-- Compare normalized keys, but resolve the directory entry with its original spelling. -/
def Alias.candidate? (key : Alias) (name : String) : Option String :=
  let found : Bool := match key with
    | .uuid expected => name.toLower == expected
    | .label expected => name == expected
  if found then some (key.folder ++ "/" ++ name) else none

@[inline] def Alias.search [Monad m] (key : Alias) (names : List String)
    (resolve : String → m (Option String)) : m (Option String) :=
  names.findSomeM? fun name =>
    match key.candidate? name with
    | some path => resolve path
    | none => pure none

/-- The streaming search tries just the matching paths in order, stopping at the
first successful resolution, without constructing the list of candidates. -/
theorem Alias.search_eq_filterMap [Monad m] [LawfulMonad m] (key : Alias) (names : List String)
    (resolve : String → m (Option String)) :
    key.search names resolve = (names.filterMap key.candidate?).findSomeM? resolve := by
  unfold search
  induction names with
  | nil => rfl
  | cons name names ih =>
    cases h : key.candidate? name <;> simp [List.findSomeM?, h, ih]

#guard parse? ["/dev/unchecked"] == some (.device "/dev/unchecked")
#guard parse? ["UUID=Aa-BB"] == some (.lookup (.uuid "aa-bb"))
#guard parse? ["LABEL=My/Disk 1"] == some (.lookup (.label "My\\x2fDisk\\x201"))
#guard (parse? ["UUID=aa", "LABEL=bb"]).isNone
#guard (parse? ["uuid=aa"]).isNone
#guard ["other", "Ab", "aB"].filterMap (Alias.uuid "ab").candidate? ==
  ["/dev/disk/by-uuid/Ab", "/dev/disk/by-uuid/aB"]
#guard (Alias.label "Disk").candidate? "disk" == none

end Findfs

private def diskAlias (key : Findfs.Alias) : IO (Option String) := do
  let .ok names ← (Linux.entries key.folder).toBaseIO | return none
  key.search names fun candidate => do
    let .ok path ← (IO.FS.realPath candidate).toBaseIO | return none
    return some path.toString

def runFindfs : Applet := Linux.linuxApplet "findfs LABEL=label|UUID=uuid|/dev/DEVICE" fun args => do
  let some query := Findfs.parse? args | Linux.usageError
  let result ← match query with
    | .device path => pure (some path)
    | .lookup key => diskAlias key
  let some path := result | return exitFail
  IO.println path
  return exitOk

abbrev FindfsApplet := AppletTag "findfs" runFindfs

end Lutils
