-- SPDX-License-Identifier: Apache-2.0
import Lutils.Ls.Options
import Lutils.Find.Listing
import Lutils.Shared.PathQuote
import Lutils.Shared.RoundUp
import Lutils.Shared.TimeUnits
import Lutils.Shared.VersionOrder

namespace Lutils

open System (FilePath)

/-- Escape a filename the way `ls` does for terminal output: controls as `?`.
Kept minimal: control characters become `?`. -/
def displayName (tty : Bool) (name : String) : String :=
  if !tty then name
  else String.ofList (name.toList.map fun c =>
    if c < ' ' && c != '\t' then '?' else c)

private def columnGap : Nat := 2

/-- Bound the number of columns by the number of names. More columns cannot
display anything and otherwise make a very wide `COLUMNS` value costly. -/
def columnCount (entryCount maxLen width : Nat) : Nat :=
  min entryCount (max 1 (width / (maxLen + columnGap)))

theorem columnCount_le_entries (entryCount maxLen width : Nat) :
    columnCount entryCount maxLen width ≤ entryCount := by
  exact Nat.min_le_left _ _

theorem columnCount_pos {entryCount : Nat} (h : 0 < entryCount)
    (maxLen width : Nat) : 0 < columnCount entryCount maxLen width := by
  exact Nat.lt_min.mpr ⟨h, Nat.lt_of_lt_of_le (by decide : 0 < 1)
    (Nat.le_max_left _ _)⟩

theorem columnCount_eq_uncapped {entryCount maxLen width : Nat}
    (h : max 1 (width / (maxLen + 2)) ≤ entryCount) :
    columnCount entryCount maxLen width = max 1 (width / (maxLen + 2)) := by
  exact Nat.min_eq_right h

theorem columnCount_eq_entries {entryCount maxLen width : Nat}
    (h : entryCount ≤ max 1 (width / (maxLen + 2))) :
    columnCount entryCount maxLen width = entryCount := by
  exact Nat.min_eq_left h

/-- Fill columns downward, skipping one full column for each step to the right. -/
private def columnIndex (rows col row : Nat) : Nat := col * rows + row

/-- Looking one column ahead also detects the right edge of a full row. -/
private theorem columnIndex_past_end (entries cols row : Nat) (positive : 0 < cols) :
    entries ≤ columnIndex (ceilDiv entries cols) cols row := by
  unfold columnIndex
  rw [Nat.mul_comm cols]
  exact Nat.le_trans (ceilDiv_bounds entries positive).1 (Nat.le_add_right _ _)

/-- Format entries in columns fitting `width`, GNU-style down-columns order. -/
def formatColumns (names : List String) (width : Nat) : String := Id.run do
  if names.isEmpty then
    return ""
  let maxLen := names.foldl (fun m s => max m s.length) 0
  let colWidth := maxLen + columnGap
  let entryCount := names.length
  let cols := columnCount entryCount maxLen width
  if cols <= 1 then
    return unlinesOf names true
  let rows := ceilDiv entryCount cols
  let arr := names.toArray
  let mut linesRev : List String := []
  for r in List.range rows do
    let mut cellsRev : List String := []
    for c in List.range cols do
      let idx := columnIndex rows c r
      if h : idx < arr.size then
        let cell := arr[idx]
        -- A short final column leaves some rows with no following cell.
        let padded := if columnIndex rows (c + 1) r < arr.size then
          cell ++ TextApplet.spaces (colWidth - cell.length)
        else cell
        cellsRev := padded :: cellsRev
    linesRev := String.join cellsRev.reverse :: linesRev
  return unlinesOf linesRev.reverse true

#guard formatColumns ["a", "b", "c", "d", "e"] 9 == "a  c  e\nb  d\n"
#guard formatColumns ["a", "b", "c", "d"] 6 == "a  c\nb  d\n"

/-- A mode from stat or lstat already encodes whether this is a link or its target. -/
def classifySuffix (style : LsIndicator) (mode : Nat) : String :=
  let special := style == .classify || style == .fileType
  match FileStat.typeBits mode with
  | FileStat.regularType =>
    if style = .classify ∧ mode &&& Lutils.Mode.executeMask ≠ 0 then "*" else ""
  | FileStat.directoryType => if style == .none then "" else "/"
  | FileStat.symlinkType => if special then "@" else ""
  | FileStat.fifoType => if special then "|" else ""
  | FileStat.socketType => if special then "=" else ""
  | _ => ""

theorem classifySuffix_regular (style : LsIndicator) (mode : Nat)
    (h : FileStat.typeBits mode = 0o100000) :
    classifySuffix style mode = "*" ↔ style = .classify ∧ mode &&& 0o111 ≠ 0 := by
  unfold classifySuffix
  rw [h]
  change (if style = .classify ∧ mode &&& 0o111 ≠ 0 then "*" else "") = "*" ↔ _
  split <;> simp_all +decide

#guard classifySuffix .classify 0o100010 == "*"
#guard classifySuffix .classify 0o104644 == ""
#guard classifySuffix .fileType 0o100755 == ""
#guard classifySuffix .fileType 0o120777 == "@"
#guard classifySuffix .slash 0o120777 == ""
#guard classifySuffix .classify 0o010644 == "|"
#guard classifySuffix .classify 0o140755 == "="

structure LsEntry where
  name : String
  path : FilePath
  stat : Option FileStat.Snapshot := none

def LsEntry.isDir (e : LsEntry) : Bool :=
  e.stat.any fun st => FileStat.kind st.info.mode == 'd'

private def extensionKey (name : String) : String :=
  if name.contains '.' then "." ++ ((name.splitOn ".").getLast?.getD "") else ""

private def sortKey (sortBy : LsSort) (entry : LsEntry) : Int :=
  match sortBy, entry.stat with
  | .size, some st => st.info.size
  | .time, some st => st.info.modified * TimeUnits.nanosPerSecond + st.modifiedNs
  | _, _ => 0

/-- Compare the original bytes before adding indicators. A version tie, such as
v02 and v2, is broken by the byte order of the two names. -/
def versionEntries (entries : List LsEntry) : List LsEntry :=
  let keyed := entries.map fun entry => (entry.name.toUTF8.toList, entry)
  let sorted := keyed.mergeSort fun a b =>
    match SortOrder.version a.1 b.1 with
    | .eq => compare a.1 b.1 != .gt
    | order => order == .lt
  sorted.map Prod.snd

/-- Removing the sort keys preserves every operand, including duplicates. -/
theorem versionEntries_perm (entries : List LsEntry) :
    (versionEntries entries).Perm entries := by
  unfold versionEntries
  refine List.Perm.trans (List.Perm.map _ (List.mergeSort_perm _ _)) ?_
  simp [Function.comp_def]

/-- Directory grouping is independent of sort direction. -/
def orderEntries (opts : LsOpts) (entries : List LsEntry) : List LsEntry :=
  let sorted :=
    if opts.sortBy == .version then versionEntries entries
    else entries.mergeSort fun a b =>
      if opts.sortBy == .extension then
        let x := extensionKey a.name
        let y := extensionKey b.name
        if x != y then x < y else a.name ≤ b.name
      else
        let x := sortKey opts.sortBy a
        let y := sortKey opts.sortBy b
        if x != y then x > y else a.name ≤ b.name
  let ordered := if opts.reverse then sorted.reverse else sorted
  if opts.groupDirs then
    let (dirs, files) := ordered.partition LsEntry.isDir
    dirs ++ files
  else ordered

#guard
  let files := ["pkg10", "pkg2", "pkg2~rc", "pkg2.zip", "pkg02"].map fun name =>
    ({ name, path := System.FilePath.mk name } : LsEntry)
  (orderEntries { sortBy := .version } files).map (·.name) ==
    ["pkg2~rc", "pkg02", "pkg2", "pkg2.zip", "pkg10"]

def LsOpts.display (opts : LsOpts) (tty : Bool) (name : String) : String :=
  if opts.shellQuote then shellQuotePath name true else displayName (tty && !opts.zero) name

def LsEntry.display (e : LsEntry) (opts : LsOpts) (tty : Bool) : String :=
  let name := opts.display tty e.name
  match e.stat with
  | none => name
  | some st => name ++ classifySuffix opts.indicator st.info.mode

namespace Ls

/-- Gregorian half-year cutoff used by GNU ls for recent timestamps. -/
private def halfYearSeconds : Int := 15_778_476

def stamp (t : LocalTime) (age : Int) : String :=
  let date := ((Calendar.monthName t.month).take 3).copy ++ " " ++ padLeft 2 ' ' (toString t.day)
  if age >= 0 && age < halfYearSeconds then
    date ++ " " ++ padLeft 2 '0' (toString t.hour) ++ ":" ++ padLeft 2 '0' (toString t.minute)
  else date ++ "  " ++ toString t.year

#guard stamp ⟨2020, 9, 13, 12, 26, 40⟩ 15778476 == "Sep 13  2020"
#guard stamp ⟨2020, 9, 13, 12, 26, 40⟩ 3600 == "Sep 13 12:26"

structure LongRow where
  mode : String
  links : String
  owner : String
  group : String
  size : String
  time : String
  name : String

/-- Numeric columns align right, names left. Widths are local to one listing. -/
def longLines (rows : List LongRow) : List String :=
  let width := fun field : LongRow → String =>
    rows.foldl (fun n row => max n (field row).length) 0
  let links := width LongRow.links
  let owner := width LongRow.owner
  let group := width LongRow.group
  let size := width LongRow.size
  let left := fun (n : Nat) (s : String) => s ++ TextApplet.spaces (n - s.length)
  rows.map fun row =>
    let ids := left owner row.owner ++ " " ++ left group row.group
    row.mode ++ " " ++ padLeft links ' ' row.links ++ " " ++ ids ++ " " ++
      padLeft size ' ' row.size ++ " " ++ row.time ++ " " ++ row.name

#guard longLines [
    ⟨"-rw-r--r--", "1", "me", "staff", "8", "Jan  1  2000", "a"⟩,
    ⟨"-rwxr-xr-x", "11", "you", "users", "10", "Jan  1  2000", "b*"⟩] ==
  ["-rw-r--r--  1 me  staff  8 Jan  1  2000 a", "-rwxr-xr-x 11 you users 10 Jan  1  2000 b*"]

end Ls
end Lutils
