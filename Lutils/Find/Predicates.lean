-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.FileStat
import Lutils.Shared.Filesystem
import Lutils.Shared.Glob
import Lutils.Shared.LocalTime
import Lutils.Shared.Path
import Lutils.Shared.PermissionBits
import Lutils.Shared.Regex
import Lutils.Shared.RoundUp
import Lutils.Shared.TimeUnits
import Lutils.Shared.UnixTime

namespace Lutils.Find

open System (FilePath)
open TimeUnits

structure Entry where
  root : String
  path : FilePath
  md : IO.FS.Metadata
  follow : Bool
  depth : Nat
  prune : IO.Ref Bool

abbrev Test := Entry → IO Bool

def always : Test := fun _ => pure true

/-- Under -L, dangling links are still selectable with -type l. -/
def targetMetadata (path : FilePath) : IO IO.FS.Metadata := do
  match ← path.metadata.toBaseIO with
  | .ok md => return md
  | .error (.noFileOrDirectory ..) | .error (.inappropriateType _ Errno.enotdir _) => path.symlinkMetadata
  | .error e => throw e

@[extern "lu_find_access"] private opaque accessible (path : @& String) (mode : UInt8) : IO Bool

/-- Keep physical and dangling links on the lstat path, including under -L. -/
def Entry.stat (e : Entry) : IO FileStat :=
  FileStat.read e.path.toString (e.follow && e.md.type != .symlink)

/-- The default find dialect escapes grouping and alternation, unlike ERE.
Keep escaped dots, backslashes, and bracket expressions intact. -/
private def emacsPattern (raw : String) : String := Id.run do
  let mut out := ""
  let mut escaped := false
  let mut bracket := false
  for c in raw.toList do
    if !escaped && c == '\\' then
      escaped := true
      continue
    let group := !bracket && (c == '(' || c == ')' || c == '|')
    if escaped != group then out := out.push '\\'
    if !escaped && c == '[' then bracket := true
    if !escaped && c == ']' then bracket := false
    escaped := false
    out := out.push c
  return if escaped then out.push '\\' else out

#guard match PosixRegex.compile (emacsPattern "lib/.*\\.\\(so\\|a\\)") true true with
  | .ok re => re.matches "lib/x.SO".toUTF8 && re.matches "lib/x.a".toUTF8 &&
      !re.matches "a/lib/x.a".toUTF8 && !re.matches "lib/x.so.1".toUTF8
  | .error _ => false

def patternTest (op raw : String) (extended : Bool) : IO Test := do
  let insensitive := op.startsWith "-i"
  if op.endsWith "lname" then
    let pattern := Glob.compile raw insensitive
    return fun e => do
      if e.md.type != .symlink then return false
      let some target := String.fromUTF8? (← Filesystem.readLinkBytes e.path.toString)
        | throw (IO.userError "expected UTF-8 link target")
      return pattern.matches target.toUTF8
  if op.endsWith "regex" then
    let pattern := if extended then raw else emacsPattern raw
    let regex ← IO.ofExcept (PosixRegex.compile pattern true insensitive)
    return fun e => pure (regex.matches e.path.toString.toUTF8)
  let full := op.endsWith "path" || op.endsWith "wholename"
  let pattern := Glob.compile raw insensitive
  return fun e =>
    let name := if full then e.path.toString else baseNameOf e.path.toString
    pure (pattern.matches name.toUTF8)

def kindTest (raw : String) (alternate : Bool) : IO Test := do
  let kinds ← (raw.splitOn ",").mapM fun s => do
    match s with
    | "f" => pure IO.FS.FileType.file
    | "d" => pure IO.FS.FileType.dir
    | "l" => pure IO.FS.FileType.symlink
    | _ => throw (IO.userError "expected f, d or l")
  return fun e => do
    let md ← if !alternate then pure e.md else
      if e.follow then e.path.symlinkMetadata else targetMetadata e.path
    return kinds.contains md.type

def emptyTest : Test := fun e => do
  if e.md.type == .dir then return (← e.path.readDir).isEmpty
  return e.md.type == .file && e.md.byteSize == 0

/-- Compare against the requested size in bytes without dividing for each entry. -/
def sizeMatches (order : Ordering) (scale limit : Nat) : Nat → Bool :=
  match order with
  | .lt => fun bytes => decide (bytes + scale ≤ limit)
  | .eq => fun bytes => decide (bytes ≤ limit ∧ limit < bytes + scale)
  | .gt => fun bytes => decide (limit < bytes)

/-- Byte thresholds implement all three comparisons on the rounded-up unit count. -/
theorem sizeMatches_iff (order : Ordering) (scale amount bytes : Nat) (pos : 0 < scale) :
    let blocks := ceilDiv bytes scale
    sizeMatches order scale (amount * scale) bytes = true ↔
      match order with
      | .lt => blocks < amount
      | .eq => blocks = amount
      | .gt => blocks > amount := by
  have lower : ceilDiv bytes scale < amount ↔ bytes + scale ≤ amount * scale := by
    cases amount with
    | zero => rw [Nat.zero_mul]; omega
    | succ n =>
      have bound := ceilDiv_lt_succ_iff bytes n pos
      rw [Nat.succ_mul]
      omega
  have upper := ceilDiv_lt_succ_iff bytes amount pos
  cases order <;> simp only [sizeMatches, decide_eq_true_eq] <;> omega

-- The `w` suffix counts two-byte words regardless of the host's register size.
private def wordBytes : Nat := 2

def parseSize (raw : String) : Except String (Nat → Bool) := do
  let (order, digits) : Ordering × List Char := match raw.toList with
    | '+' :: rest => (.gt, rest)
    | '-' :: rest => (.lt, rest)
    | rest => (.eq, rest)
  let (number, suffix) := digits.span Char.isDigit
  let some amount := (String.ofList number).toNat? | throw "expected a size"
  let scale ← match suffix with
    | [] | ['b'] => pure ByteUnits.blockBytes
    | ['c'] => pure 1
    | ['w'] => pure wordBytes
    | ['k'] => pure ByteUnits.bytesPerKiB
    | ['M'] => pure ByteUnits.bytesPerMiB
    | ['G'] => pure ByteUnits.bytesPerGiB
    | _ => throw "unknown size unit"
  return sizeMatches order scale (amount * scale)

#guard ((parseSize "1").toOption.map fun test => [0, 1, 512, 513].map test) ==
  some [false, true, true, false]
#guard ((parseSize "+1k").toOption.map fun test => [1024, 1025].map test) == some [false, true]
#guard ((parseSize "-2w").toOption.map fun test => [2, 3].map test) == some [true, false]
#guard ((parseSize "0c").toOption.map (· 0)) == some true
#guard ((parseSize "-0").toOption.map (· 0)) == some false
#guard (parseSize "+").toOption.isNone
#guard (parseSize "2KB").toOption.isNone

def sizeTest (raw : String) : IO Test := do
  let test ← IO.ofExcept (parseSize raw)
  return fun e => pure (test e.md.byteSize.toNat)

/-- The POSIX access flags select a check on the calling process. -/
private def accessFlag : String → UInt8
  | "-readable" => 4  -- R_OK
  | "-writable" => 2  -- W_OK
  | _ => 1            -- X_OK

def accessTest (op : String) : Test := fun e =>
  accessible e.path.toString (accessFlag op)

/-- Copy a single rwx triplet to each requested class. An omitted class
selects everyone, just like an explicit `a`. -/
private def classPermissions (who : String) (bits : Nat) : Nat :=
  let allClasses := who.isEmpty || who.contains 'a'
  let user := if allClasses || who.contains 'u' then bits <<< Mode.userShift else 0
  let group := if allClasses || who.contains 'g' then bits <<< Mode.groupShift else 0
  let other := if allClasses || who.contains 'o' then bits else 0
  user ||| group ||| other

private def permissionMask (mode : String) : Except String Nat := do
  if mode.isEmpty then throw "missing mode"
  if let [who, permissions] := mode.splitOn "=" then
    unless who.toList.all (fun c => "augo".toList.contains c) do
      throw "invalid permission class"
    let mut bits : Nat := 0
    for c in permissions.toList do
      match c with
      | 'r' => bits := bits ||| (1 <<< Mode.readBit)
      | 'w' => bits := bits ||| (1 <<< Mode.writeBit)
      | 'x' => bits := bits ||| (1 <<< Mode.executeBit)
      | _ => throw "expected r, w or x"
    return classPermissions who bits
  let mut mask := 0
  for c in mode.toList do
    if c < '0' || c > '7' then throw "expected octal mode"
    mask := 8 * mask + (c.toNat - '0'.toNat)
    if mask > Mode.permissionMask then throw "invalid mode"
  return mask

private def parsePerm (raw : String) : Except String (Nat → Bool) := do
  let allBits := raw.startsWith "-"
  let anyBit := raw.startsWith "/"
  let mask ← permissionMask (if allBits || anyBit then (raw.drop 1).copy else raw)
  if allBits then return fun bits => (bits &&& mask) == mask
  if anyBit then return fun bits => mask == 0 || (bits &&& mask) != 0
  return fun bits => bits == mask

#guard (permissionMask "ug=rx").toOption == some 0o550
#guard (permissionMask "=w").toOption == some 0o222
#guard (permissionMask "7777").toOption == some 4095 && (permissionMask "10000").toOption.isNone
#guard ((parsePerm "-u=rw").toOption.map fun p => [0o644, 0o444].map p) == some [true, false]
#guard ((parsePerm "/0").toOption.map fun p => [0, 0o755].map p) == some [true, true]
#guard (parsePerm "/").toOption.isNone

def permTest (raw : String) : IO Test := do
  let test ← IO.ofExcept (parsePerm raw)
  return fun e => do
    return test (← e.stat).permissions

def newerTest (raw : String) (follow : Bool) : IO Test := do
  let ref : FilePath := raw
  let md ← if follow then targetMetadata ref else ref.symlinkMetadata
  return fun e => pure (compare e.md.modified md.modified == .gt)

/-- Compare both halves of the file identity, with the same link policy as
-newer. A dangling reference can still match its own link under -L. -/
def sameFileTest (raw : String) (follow : Bool) : IO Test := do
  let dereference ← if follow then do
      pure ((← targetMetadata raw).type != .symlink)
    else pure false
  let ref ← FileStat.read raw dereference
  return fun e => do
    let st ← e.stat
    return st.device == ref.device && st.inode == ref.inode

private def wallSeconds (t : LocalTime) : Option Int := do
  if hm : 1 ≤ t.month ∧ t.month ≤ 12 then
    if hd : 1 ≤ t.day ∧ t.day ≤ 31 then
      let date ← Std.Time.PlainDate.ofYearMonthDay? (.ofInt t.year)
        (.ofNat t.month hm) (.ofNat t.day hd)
      return date.toEpochDay.toInt * secondsPerDay +
        t.hour * secondsPerHour + t.minute * secondsPerMinute + t.second
    else none
  else none

/-- Interpret unzoned calendar dates in the local time zone. Recheck the
offset at the resulting instant to account for daylight-saving transitions. -/
private def cutoffNanos (raw : String) : IO Int := do
  let some (.fixed wall) := (UnixTime.parse (raw ++ " UTC")).toOption
    | return (← UnixTime.resolve raw).toNanos
  let mut instant := wall.seconds
  let maxZoneAttempts := 3
  for _ in [:maxZoneAttempts] do
    let some localSec := wallSeconds (← LocalTime.ofSeconds instant.toInt64)
      | throw (IO.userError "invalid local date")
    if localSec == wall.seconds then return instant * nanosPerSecond + wall.nanos.val
    instant := instant + (wall.seconds - localSec)
  throw (IO.userError "nonexistent local time")

private def modifiedNanos (mtime : IO.FS.SystemTime) : Int :=
  mtime.sec * nanosPerSecond + mtime.nsec.toNat

/-- Converting to nanoseconds preserves the strict ordering of normalized
timestamps, including times before the Unix epoch. -/
private theorem newerThan_iff (stamp : UnixTime) (t : IO.FS.SystemTime)
    (valid : t.nsec.toNat < nanosPerSecond) :
    stamp.toNanos < modifiedNanos t ↔
      stamp.seconds < t.sec ∨ stamp.seconds = t.sec ∧ stamp.nanos.val < t.nsec.toNat := by
  unfold modifiedNanos UnixTime.toNanos
  have bound := stamp.nanos.isLt
  unfold nanosPerSecond at valid bound ⊢
  omega

#guard modifiedNanos ⟨1, 1⟩ == 1000000001
#guard 1000000001 < modifiedNanos ⟨1, 2⟩
#guard modifiedNanos ⟨-1, 999999999⟩ == -1

def newerTimeTest (raw : String) : IO Test := do
  let cutoff ← cutoffNanos raw
  return fun e => pure (decide (cutoff < modifiedNanos e.md.modified))

end Lutils.Find
