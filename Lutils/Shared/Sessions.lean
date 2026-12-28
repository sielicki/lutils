-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.Common
import Lutils.Shared.LocalTime

namespace Lutils.Posix.Utmp

/-- Field offsets and sizes come from the host's utmpx ABI. -/
structure Layout where
  size : Nat
  littleEndian : Bool
  kind : Nat × Nat
  pid : Nat × Nat
  user : Nat × Nat
  line : Nat × Nat
  host : Nat × Nat
  seconds : Nat × Nat

@[extern "lu_utmp_layout"] private opaque layoutFields : IO (Array Nat)

private def layout : IO Layout := do
  let [size, littleEndian, kind, kindBytes, pid, pidBytes, user, userBytes,
       line, lineBytes, host, hostBytes, seconds, secondsBytes] := (← layoutFields).toList
    | throw (IO.userError "invalid utmpx layout")
  if size == 0 then throw (IO.userError "empty utmpx record")
  return ⟨size, littleEndian == 1, (kind, kindBytes), (pid, pidBytes), (user, userBytes),
    (line, lineBytes), (host, hostBytes), (seconds, secondsBytes)⟩

private def field (row : ByteArray) (part : Nat × Nat) : ByteArray :=
  let (offset, width) := part
  row.extract offset (offset + width)

private def numeric (abi : Layout) (row : ByteArray) (part : Nat × Nat) : Nat :=
  let bytes := (field row part).toList
  let digits := if abi.littleEndian then bytes.reverse else bytes
  digits.foldl (fun n b => n * UInt8.size + b.toNat) 0

private def timestamp (abi : Layout) (row : ByteArray) : Int64 :=
  let raw : Int := numeric abi row abi.seconds
  let (_, secondsBytes) := abi.seconds
  let modulus : Int := ↑(UInt8.size ^ secondsBytes)
  let signBit := modulus / 2
  (if raw < signBit then raw else raw - modulus).toInt64

private def label (row : ByteArray) (part : Nat × Nat) : String :=
  let bytes := (field row part).toList.takeWhile (· != Ascii.Control.nul.byte)
  -- Only C0 controls other than tab are replaced. Keep DEL and UTF-8 bytes.
  decodeLossy ⟨(bytes.map fun b =>
    if b < ' '.toNat.toUInt8 && b != Ascii.Control.ht.byte then '?'.toNat.toUInt8 else b).toArray⟩

#guard label ⟨#[9, 31, 127, 195, 169, 0, 65]⟩ (0, 7) == "\t?\x7fé"

-- native/accounts.cpp checks RUN_LVL and USER_PROCESS against the host headers.
private def runlevelType : Nat := 1
private def userProcessType : Nat := 7

def runlevel? (abi : Layout) (row : ByteArray) : Option UInt32 :=
  if row.size = abi.size ∧ numeric abi row abi.kind = runlevelType then
    some (numeric abi row abi.pid).toUInt32
  else none

structure Login where
  user : String
  line : String
  host : String
  seconds : Int64

def login? (abi : Layout) (row : ByteArray) : Option Login := do
  guard (row.size == abi.size && numeric abi row abi.kind == userProcessType)
  let user := label row abi.user
  guard (!user.isEmpty)
  return ⟨user, label row abi.line, label row abi.host, timestamp abi row⟩

def Login.render (entry : Login) (stamp : String) : String :=
  "\t".intercalate [entry.user, entry.line, stamp, entry.host]

private def exampleLayout : Layout :=
  ⟨16, true, (0, 2), (4, 4), (8, 4), (12, 2), (14, 2), (4, 4)⟩

#guard runlevel? exampleLayout ⟨#[1, 0, 0, 0, 53, 51, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩ == some 0x3335
#guard (runlevel? exampleLayout ⟨#[1, 0, 0, 0, 53, 51, 0, 0]⟩).isNone
#guard (login? exampleLayout ⟨#[7, 0, 0, 0, 255, 255, 255, 255, 97, 0, 98, 0, 10, 0, 65, 66]⟩).any
  fun entry => entry.seconds == -1 && entry.render "time" == "a\t?\ttime\tAB"

-- A short final record is ignored. Reads may also split a complete record.
private def nextRow (file : IO.FS.Handle) (size : Nat) : IO (Option ByteArray) := do
  let mut row := ByteArray.empty
  while row.size < size do
    let chunk ← try file.read (size - row.size).toUSize catch _ =>
      throw (IO.userError "cannot read login records")
    if chunk.isEmpty then return none
    row := row ++ chunk
  return some row

def runlevelRecord (path : String) : IO (Option UInt32) := do
  try
    let abi ← layout
    let file ← IO.FS.Handle.mk path .read
    repeat
      let some row ← nextRow file abi.size | break
      if let some value := runlevel? abi row then return some value
    return none
  catch _ => return none

def readSessions (path : String) : IO (List String) := do
  let abi ← layout
  let file ← IO.FS.Handle.mk path .read
  let mut rows : Array String := #[]
  repeat
    let some row ← nextRow file abi.size | break
    let some entry := login? abi row | continue
    let stamp ← try LocalTime.render <$> LocalTime.ofSeconds entry.seconds catch _ => pure "?"
    rows := rows.push (entry.render stamp)
  return rows.toList

end Lutils.Posix.Utmp

namespace Lutils.Posix

def sessions (args : List String) (history : Bool) : IO (List String) := do
  let path ← match args with
    | [] =>
        let file : System.FilePath := if history then "/var/log/wtmp" else "/var/run/utmp"
        if !(← file.pathExists) then return []
        pure file.toString
    | [file] => pure file
    | _ => throw (IO.userError "expected a single login database")
  Utmp.readSessions path

end Lutils.Posix
