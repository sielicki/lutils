-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

open Linux

namespace Ipcs

inductive Table where
  | msg | shm | sem
  deriving DecidableEq

def Table.flag : Table → Char
  | .msg => 'q'
  | .shm => 'm'
  | .sem => 's'

def tableOrder : List Table := [.msg, .shm, .sem]

def allTables (flags : List Char) : Bool :=
  flags.contains 'a' || !tableOrder.any (fun t => flags.contains t.flag)

def selectTables (flags : List Char) : List Table :=
  let all := allTables flags
  tableOrder.filter (fun t => all || flags.contains t.flag)

theorem selectTables_sublist (flags : List Char) :
    (selectTables flags).Sublist tableOrder :=
  List.filter_sublist

/-- Repeated selectors never cause a second read of the same table. -/
theorem count_selectTables (flags : List Char) (t : Table) :
    (selectTables flags).count t = if allTables flags = true ∨ t.flag ∈ flags then 1 else 0 := by
  have covered : t ∈ tableOrder := by cases t <;> decide
  have unique := (selectTables_sublist flags).nodup (by decide)
  rw [unique.count]
  simp [selectTables, covered]

private def validGroup : List Char → Bool
  | '-' :: c :: cs => (c :: cs).all (fun f => "aqmsl".contains f)
  | _ => false

def parseFlags (args : List String) : Option (List Char) :=
  let groups := args.map String.toList
  if groups.all validGroup then some (groups.flatMap List.tail) else none

/-- Parsing in batches preserves every flag and rejects a bad group in either batch. -/
theorem parseFlags_append (xs ys : List String) :
    parseFlags (xs ++ ys) = (do
      let left ← parseFlags xs
      let right ← parseFlags ys
      return left ++ right) := by
  simp only [parseFlags, List.map_append, List.all_append, List.flatMap_append]
  cases (xs.map String.toList).all validGroup <;> cases (ys.map String.toList).all validGroup <;> rfl

structure Query where
  root : System.FilePath
  tables : List Table
  limits : Bool

def parseQuery (args : List String) : Option Query := do
  let (root, rest) := match args with
    | "--sysroot" :: path :: opts => (System.FilePath.mk path, opts)
    | _ => (System.FilePath.mk "/", args)
  let flags ← parseFlags rest
  return ⟨root, selectTables flags, flags.contains 'l'⟩

#guard (parseQuery []).map Query.tables == some tableOrder
#guard (parseQuery ["-l"]).any fun q => q.limits && q.tables == tableOrder
#guard (parseQuery ["-sqa"]).map Query.tables == some tableOrder
#guard (parseQuery ["--sysroot", "/tmp", "-ms", "-qml"]).any fun q =>
  q.root.toString == "/tmp" && q.limits && q.tables == tableOrder
#guard (parseQuery ["-sq", "-s"]).map Query.tables == some [.msg, .sem]
#guard (parseQuery ["-q", "--sysroot", "/tmp"]).isNone
#guard (parseQuery ["q"]).isNone
#guard (parseQuery ["--sysroot"]).isNone
#guard (parseQuery ["-"]).isNone
#guard (parseQuery ["--"]).isNone
#guard (parseQuery ["-a", "-qx"]).isNone

-- Linux SHMMIN and SEMVMX limits are fixed, unlike the sysctl values.
private def minSegmentBytes : Nat := 1
private def maxSemaphoreValue : Nat := 32767

def printLimits (root : System.FilePath) (table : Table) : IO Unit := do
  let limit := fun key : String => textAt (root / "proc/sys/kernel" / key).toString
  match table with
  | .msg =>
    IO.println "------ Messages: Limits --------"
    IO.println s!"max queues system wide = {← limit "msgmni"}"
    IO.println s!"max size of message (bytes) = {← limit "msgmax"}"
    IO.println s!"default max size of queue (bytes) = {← limit "msgmnb"}"
  | .shm =>
    let bytes ← number (← limit "shmmax")
    IO.println "------ Shared Memory Limits --------"
    IO.println s!"max number of segments = {← limit "shmmni"}"
    IO.println s!"max seg size (kbytes) = {bytes / ByteUnits.bytesPerKiB}"
    IO.println s!"max total shared memory (pages) = {← limit "shmall"}"
    IO.println s!"min seg size (bytes) = {minSegmentBytes}"
  | .sem =>
    let [perArray, total, ops, arrays] := wordsOf (← limit "sem") | usageError
    IO.println "------ Semaphore Limits --------"
    IO.println s!"max number of arrays = {arrays}"
    IO.println s!"max semaphores per array = {perArray}"
    IO.println s!"max semaphores system wide = {total}"
    IO.println s!"max ops per semop call = {ops}"
    IO.println s!"semaphore max value = {maxSemaphoreValue}"

private def ipcColumns (widths : List Nat) (values : List String) : String :=
  " ".intercalate (List.zipWith (fun w (s : String) =>
    s ++ TextApplet.spaces (w - s.length)) widths values)

private def common := ipcColumns [10, 10, 10, 10]

private structure Layout where
  file : String
  title : String
  idCol : String
  labels : List String
  widths : List Nat

private def Table.layout : Table → Layout
  | .msg => ⟨"msg", "Message Queues", "msqid", ["used-bytes", "messages"], [12, 12]⟩
  | .shm => ⟨"shm", "Shared Memory Segments", "shmid", ["bytes", "nattch", "status"], [10, 10, 12]⟩
  | .sem => ⟨"sem", "Semaphore Arrays", "semid", ["nsems"], [10]⟩

-- /proc/sysvipc prints octal digits, which parseNumber reads as decimal.
-- Split off the last three digits before interpreting the leading flags.
private def permissionScale : Nat := 1000

private def segmentStatus (mode : Nat) : String :=
  let flags := mode / permissionScale
  let shmDest := 1
  let shmLocked := 2
  let dest := if flags &&& shmDest != 0 then "dest" else ""
  let locked := if flags &&& shmLocked != 0 then "locked" else ""
  ipcColumns [6, 6] [dest, locked]

#guard [777, 1600, 2600, 3600].map (wordsOf ∘ segmentStatus) ==
  [[], ["dest"], ["locked"], ["dest", "locked"]]

def renderRow (table : Table) (names : List (String × String)) (header : List String)
    (line : String) : Except String String := do
  let fields := header.zip (wordsOf line)
  let get := fun key : String => (fields.lookup key).getD ""
  let some raw := (get "key").toInt? | throw "invalid arguments (see --help)"
  let unsignedKey := (raw % Int.ofNat UInt32.size).toNat
  let key := "0x" ++ padLeft 8 '0' (String.ofList (Nat.toDigits 16 unsignedKey)).toLower
  let uid := get "uid"
  let owner := ((names.lookup uid).getD uid).take (if table == .sem then 9 else 10)
  let mode ← parseNumber (get "perms")
  let details := match table with
    | .msg => [get "cbytes", get "qnum"]
    | .shm => [get "size", get "nattch", segmentStatus mode]
    | .sem => [get "nsems"]
  let basic := common [key, get table.layout.idCol, owner.copy, toString (mode % permissionScale)]
  return basic ++ " " ++ ipcColumns table.layout.widths details

#guard (renderRow .msg [("100", "owner")] ["key", "msqid", "perms", "cbytes", "qnum", "uid"]
    "0 1 640 256 7 100").toOption.map wordsOf == some ["0x00000000", "1", "owner", "640", "256", "7"]
#guard (renderRow .shm [] ["uid", "shmid", "key", "size", "perms", "nattch"]
    "200 2 -1 4096 3600 1").toOption.map wordsOf ==
  some ["0xffffffff", "2", "200", "600", "4096", "1", "dest", "locked"]
#guard (renderRow .sem [("100", "longownername")] ["key", "semid", "perms", "nsems", "uid"]
    "10 3 666 50 100").toOption.map wordsOf == some ["0x0000000a", "3", "longowner", "666", "50"]
#guard match renderRow .msg [] ["key", "perms"] "bad bad" with
  | .error msg => msg == "invalid arguments (see --help)"
  | _ => false
#guard match renderRow .msg [] ["key", "perms"] "0 bad" with
  | .error msg => msg == "invalid number: bad"
  | _ => false

def printTable (root : System.FilePath) (table : Table) : IO Unit := do
  let layout := table.layout
  let header :: lines ← rows (root / "proc/sysvipc" / layout.file).toString | usageError
  let users ← try rows (root / "etc/passwd").toString catch _ => pure []
  let names := users.filterMap fun line => match line.splitOn ":" with
    | name :: _ :: uid :: _ => some (uid, name)
    | _ => none
  let columns := wordsOf header
  IO.println s!"------ {layout.title} --------"
  let labels := common ["key", layout.idCol, "owner", "perms"]
  IO.println (labels ++ " " ++ ipcColumns layout.widths layout.labels)
  for line in lines do
    IO.println (← IO.ofExcept (renderRow table names columns line))

end Ipcs

def runIpcs : Applet := linuxApplet "ipcs [--sysroot DIR] [-aqms] [-l]" fun args => do
  let some q := Ipcs.parseQuery args | usageError
  IO.println ""
  for table in q.tables do
    if q.limits then Ipcs.printLimits q.root table else Ipcs.printTable q.root table
    IO.println ""
  return exitOk

abbrev IpcsApplet := AppletTag "ipcs" runIpcs

end Lutils
