-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

open Linux

private def ipcLimits (root : System.FilePath) (table : String) : IO Unit := do
  let limit := fun key : String => textAt (root / "proc/sys/kernel" / key).toString
  match table with
  | "msg" =>
    IO.println "------ Messages: Limits --------"
    IO.println s!"max queues system wide = {← limit "msgmni"}"
    IO.println s!"max size of message (bytes) = {← limit "msgmax"}"
    IO.println s!"default max size of queue (bytes) = {← limit "msgmnb"}"
  | "shm" =>
    let bytes ← number (← limit "shmmax")
    IO.println "------ Shared Memory Limits --------"
    IO.println s!"max number of segments = {← limit "shmmni"}"
    IO.println s!"max seg size (kbytes) = {bytes / 1024}"
    IO.println s!"max total shared memory (pages) = {← limit "shmall"}"
    IO.println "min seg size (bytes) = 1" -- Linux SHMMIN
  | _ =>
    let [perArray, total, ops, arrays] := wordsOf (← limit "sem") | usageError
    IO.println "------ Semaphore Limits --------"
    IO.println s!"max number of arrays = {arrays}"
    IO.println s!"max semaphores per array = {perArray}"
    IO.println s!"max semaphores system wide = {total}"
    IO.println s!"max ops per semop call = {ops}"
    IO.println "semaphore max value = 32767" -- Linux SEMVMX

private def ipcColumns (widths : List Nat) (values : List String) : String :=
  " ".intercalate (List.zipWith (fun w (s : String) =>
    s ++ TextApplet.spaces (w - s.length)) widths values)

private def ipcTable (root : System.FilePath) (table : String) : IO Unit := do
  let header :: lines ← rows (root / "proc/sysvipc" / table).toString | usageError
  let users ← try rows (root / "etc/passwd").toString catch _ => pure []
  let names := users.filterMap fun line => match line.splitOn ":" with
    | name :: _ :: uid :: _ => some (uid, name)
    | _ => none
  let (title, idCol, labels, widths) := match table with
    | "msg" => ("Message Queues", "msqid", ["used-bytes", "messages"], [12, 12])
    | "shm" => ("Shared Memory Segments", "shmid", ["bytes", "nattch", "status"], [10, 10, 12])
    | _ => ("Semaphore Arrays", "semid", ["nsems"], [10])
  let common := ipcColumns [10, 10, 10, 10]
  IO.println s!"------ {title} --------"
  IO.println (common ["key", idCol, "owner", "perms"] ++ " " ++ ipcColumns widths labels)
  for line in lines do
    let fields := (wordsOf header).zip (wordsOf line)
    let get := fun key : String => (fields.lookup key).getD ""
    let some raw := (get "key").toInt? | usageError
    let key := "0x" ++ padLeft 8 '0' (String.ofList (Nat.toDigits 16 (raw % 4294967296).toNat)).toLower
    let uid := get "uid"
    let owner := ((names.lookup uid).getD uid).take (if table == "sem" then 9 else 10)
    -- procfs gives octal mode digits. The leading digit holds SHM_DEST and SHM_LOCKED.
    let mode ← number (get "perms")
    let dest := if mode / 1000 % 2 == 1 then "dest" else ""
    let locked := if mode / 2000 % 2 == 1 then "locked" else ""
    let details := match table with
      | "msg" => [get "cbytes", get "qnum"]
      | "shm" => [get "size", get "nattch", ipcColumns [6, 6] [dest, locked]]
      | _ => [get "nsems"]
    let basic := common [key, get idCol, owner.copy, toString (mode % 1000)]
    IO.println (basic ++ " " ++ ipcColumns widths details)

def runIpcs : Applet := linuxApplet "ipcs [--sysroot DIR] [-aqms] [-l]" fun args => do
  let (root, rest) := match args with
    | "--sysroot" :: path :: opts => (System.FilePath.mk path, opts)
    | _ => (System.FilePath.mk "/", args)
  let mut flags := ""
  for arg in rest do
    unless arg.startsWith "-" && arg != "-" do usageError
    flags := flags ++ (arg.drop 1).copy
  unless flags.toList.all (fun c => "aqmsl".contains c) do usageError
  let all := flags.contains 'a' || !flags.toList.any (fun c => "qms".contains c)
  IO.println ""
  for (flag, table) in [('q', "msg"), ('m', "shm"), ('s', "sem")] do
    if all || flags.contains flag then
      if flags.contains 'l' then ipcLimits root table else ipcTable root table
      IO.println ""
  return exitOk

abbrev IpcsApplet := AppletTag "ipcs" runIpcs

end Lutils
