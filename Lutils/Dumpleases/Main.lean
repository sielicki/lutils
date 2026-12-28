-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Calendar
import Lutils.Shared.TimeUnits

namespace Lutils

open Lutils.TimeUnits

private def leaseNumber (bytes : ByteArray) : Nat :=
  bytes.toList.foldl (fun n b => n * UInt8.size + b.toNat) 0

private def leaseClock (seconds : Nat) : String :=
  (Calendar.clock (Int.ofNat seconds)).render

private def leaseTime (expires now : Nat) (absolute decimal : Bool) : String := Id.run do
  if expires <= now then return "expired"
  let left := expires - now
  if decimal then return toString (if absolute then expires else left)
  if !absolute then
    let days := left / secondsPerDay
    return (if days == 0 then "" else s!"{days} days ") ++ leaseClock left
  let days := expires / secondsPerDay
  let date := Std.Time.PlainDate.ofEpochDay (.ofInt (Int.ofNat days))
  let weekdays := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  let weekday := (weekdays[(days + 4) % 7]?).getD ""
  let month := ((Calendar.monthName date.month.val.toNat).take 3).copy
  let day := padLeft 2 ' ' (toString date.day.val)
  return s!"{weekday} {month} {day} {leaseClock expires} {date.year.toInt}"

#guard leaseTime 86401 2 false false == "23:59:59"
#guard leaseTime 86401 1 false false == "1 days 00:00:00"
#guard leaseTime 86400 0 true false == "Fri Jan  2 00:00:00 1970"

private def leaseColumn (width : Nat) (s : String) : String :=
  s ++ TextApplet.spaces (width - s.length)

namespace LeaseFile

-- A network-order write timestamp precedes the fixed-width udhcpd records.
private def timestampBytes := 8
private def durationBytes := 4
private def ipBytes := 4
private def macBytes := 6
private def nameBytes := 20
private def ipOffset := durationBytes
private def macOffset := ipOffset + ipBytes
private def nameOffset := macOffset + macBytes
private def recordBytes := nameOffset + nameBytes + 2  -- trailing padding

private def recordCount (size : Nat) : Nat := (size - timestampBytes) / recordBytes

private def columns (mac ip host expires : String) : String :=
  leaseColumn 18 mac ++ leaseColumn 16 ip ++ leaseColumn nameBytes host ++ expires

private def row (data : ByteArray) (index written now : Nat) (absolute decimal : Bool) : String :=
  let pos := timestampBytes + recordBytes * index
  let field := fun (start stop : Nat) => data.extract (pos + start) (pos + stop)
  let expires := written + leaseNumber (field 0 ipOffset)
  let ip := ".".intercalate ((field ipOffset macOffset).toList.map toString)
  let mac := ":".intercalate ((field macOffset nameOffset).toList.map fun b =>
    padLeft 2 '0' (String.ofList (Nat.toDigits 16 b.toNat)).toLower)
  -- Reserve the last byte of the name for its terminating NUL.
  let name := (field nameOffset (nameOffset + nameBytes - 1)).toList.takeWhile (· != 0)
  let host := String.ofList (name.map fun b =>
    if b >= ' '.toNat.toUInt8 && b <= '~'.toNat.toUInt8 then Char.ofNat b.toNat else '?')
  columns mac ip host (leaseTime expires now absolute decimal)

#guard recordCount 43 == 0 && recordCount 44 == 1 && recordCount 80 == 2
#guard
  let file := ByteArray.mk #[0,0,0,0,0,0,0,10, 0,0,1,0, 192,0,2,5, 170,187,0,204,1,255,
    97,31,126,0,98,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0]
  row file 0 10 11 false true ==
    "aa:bb:00:cc:01:ff 192.0.2.5       a?~                 255"

end LeaseFile

def runDumpleases : Applet :=
  TextApplet.run "dumpleases [-a|-r] [-d] [-f FILE]" fun args => do
    let opts ← TextApplet.parse args
      ["-a", "-r", "-d", "--absolute", "--remaining", "--decimal"] ["-f", "--file"]
    let absolute := opts.has "-a" || opts.has "--absolute"
    let decimal := opts.has "-d" || opts.has "--decimal"
    if !opts.operands.isEmpty || (absolute && (opts.has "-r" || opts.has "--remaining")) then
      throw (IO.userError "invalid arguments")
    let file := opts.get "-f" (opts.get "--file" "/var/lib/misc/udhcpd.leases")
    let data ← IO.FS.readBinFile file
    let now := (← Calendar.now).toNat
    let written := min now (leaseNumber (data.extract 0 LeaseFile.timestampBytes))
    IO.println (LeaseFile.columns "Mac Address" "IP Address" "Host Name"
      (if absolute then "Expires at" else "Expires in"))
    for i in [:LeaseFile.recordCount data.size] do
      IO.println (LeaseFile.row data i written now absolute decimal)
    return exitOk

abbrev DumpleasesApplet := AppletTag "dumpleases" runDumpleases

end Lutils
