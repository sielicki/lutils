-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Calendar
import Lutils.Shared.FileStat
import Lutils.Shared.LocalTime
import Lutils.Shared.PermissionBits
import Lutils.Shared.RoundUp
import Lutils.Shared.TimeUnits

namespace Lutils.Find

/-- The extra stat fields used by -printf. -/
def statDirective (st : FileStat) : Char → String
  | 'D' => toString st.device
  | 'i' => toString st.inode
  | _ => String.ofList (Nat.toDigits 8 st.permissions)

private def modeGroup (bits : Nat) (special : Bool) (on off : Char) : List Char :=
  let exec := bits.testBit Mode.executeBit
  [if bits.testBit Mode.readBit then 'r' else '-',
   if bits.testBit Mode.writeBit then 'w' else '-',
   if special then (if exec then on else off) else (if exec then 'x' else '-')]

def modeText (mode : Nat) : String :=
  String.ofList (FileStat.kind mode ::
    (modeGroup (mode >>> Mode.userShift) (mode &&& Mode.setuidMask != 0) 's' 'S' ++
     modeGroup (mode >>> Mode.groupShift) (mode &&& Mode.setgidMask != 0) 's' 'S' ++
     modeGroup mode (mode &&& Mode.stickyMask != 0) 't' 'T'))

theorem modeText_length (mode : Nat) : (modeText mode).length = 10 := by
  simp [modeText, modeGroup]

#guard modeText 0o104754 == "-rwsr-xr--"
#guard modeText 0o107644 == "-rwSr-Sr-T"
#guard modeText 0o043775 == "drwxrwsr-t"
#guard modeText 0o120777 == "lrwxrwxrwx"

def listingBlocks (posix : Bool) (blocks : Nat) : Nat :=
  if posix then blocks else ceilDiv blocks 2

/-- The default KiB count includes one extra 512-byte unit exactly when odd. -/
theorem listingBlocks_rounding (blocks : Nat) :
    listingBlocks false blocks * 2 = listingBlocks true blocks + blocks % 2 := by
  change (blocks + 2 - 1) / 2 * 2 = blocks + blocks % 2
  omega

private def listingSize (st : FileStat) : String := Id.run do
  let kind := FileStat.kind st.mode
  if kind == 'c' || kind == 'b' then
    if let some (major, minor) := st.rdev then
      return padLeft 3 ' ' (toString major) ++ ", " ++ padLeft 3 ' ' (toString minor)
  return toString st.size

-- Recent entries display a clock time. Allow one hour of future clock skew.
private def recentDays : Nat := 180

private def listingStamp (t : LocalTime) (age : Int) : String :=
  let date := ((Calendar.monthName t.month).take 3).copy ++ " " ++ padLeft 2 ' ' (toString t.day)
  if -Int.ofNat TimeUnits.secondsPerHour ≤ age &&
      age ≤ Int.ofNat (recentDays * TimeUnits.secondsPerDay) then
    date ++ " " ++ padLeft 2 '0' (toString t.hour) ++ ":" ++ padLeft 2 '0' (toString t.minute)
  else date ++ "  " ++ toString t.year

def listingFields (st : FileStat) (posix : Bool) (t : LocalTime) (now : Int)
    (owner group : String) : Array String :=
  #[toString st.inode, toString (listingBlocks posix st.blocks), modeText st.mode,
    toString st.links, owner, group, listingSize st, listingStamp t (now - st.modified)]

#guard
  let st : FileStat := ⟨12, 42, 0o060640, 1, 0, 6, 0, 3, 0, some (8, 2)⟩
  let t : LocalTime := { year := 1970, month := 1, day := 1, hour := 0, minute := 0, second := 0 }
  listingFields st false t (-3600) "root" "disk" ==
    #["42", "2", "brw-r-----", "1", "root", "disk", "  8,   2", "Jan  1 00:00"] &&
  listingFields { st with mode := 0o100640, size := 17 } true t (180 * 86400 + 1) "root" "disk" ==
    #["42", "3", "-rw-r-----", "1", "root", "disk", "17", "Jan  1  1970"] &&
  ['D', 'i', 'm'].map (statDirective st) == ["12", "42", "640"]

/-- Widen columns as values grow. Only owner and group are left-aligned. -/
def listingColumns (widths : Array Nat) (fields : Array String) : Array Nat × String := Id.run do
  let mut sizes := #[]
  let mut out := ""
  for h : i in [:fields.size] do
    let value := fields[i]
    let width := max (widths[i]?.getD 0) value.length
    sizes := sizes.push width
    let spaces := String.ofList (List.replicate (width - value.length) ' ')
    if i == 4 || i == 5 then out := out ++ value ++ spaces
    else out := out ++ spaces ++ value
    out := out.push ' '
  return (sizes, out)

#guard listingColumns #[2, 1, 0, 1, 3] #["4", "32", "-", "2", "me"] ==
  (#[2, 2, 1, 1, 3], " 4 32 - 2 me  ")

end Lutils.Find
