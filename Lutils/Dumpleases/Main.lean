-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Calendar
import Lutils.Shared.TimeUnits

namespace Lutils

open Lutils.TimeUnits

private def leaseNumber (bytes : ByteArray) : Nat :=
  bytes.toList.foldl (fun n b => n * 256 + b.toNat) 0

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
    let written := min now (leaseNumber (data.extract 0 8))
    IO.println (leaseColumn 18 "Mac Address" ++ leaseColumn 16 "IP Address" ++
      leaseColumn 20 "Host Name" ++ (if absolute then "Expires at" else "Expires in"))
    -- Each network-order record contains a duration, IPv4, MAC, name and padding.
    for i in [:(data.size - 8) / 36] do
      let pos := 8 + 36 * i
      let expires := written + leaseNumber (data.extract pos (pos + 4))
      let ip := ".".intercalate ((data.extract (pos + 4) (pos + 8)).toList.map toString)
      let mac := ":".intercalate ((data.extract (pos + 8) (pos + 14)).toList.map fun b =>
        padLeft 2 '0' (String.ofList (Nat.toDigits 16 b.toNat)).toLower)
      let name := (data.extract (pos + 14) (pos + 33)).toList.takeWhile (· != 0)
      let host := String.ofList (name.map fun b =>
        if b >= 32 && b < 127 then Char.ofNat b.toNat else '?')
      IO.println (mac ++ " " ++ leaseColumn 16 ip ++ leaseColumn 20 host ++
        leaseTime expires now absolute decimal)
    return exitOk

abbrev DumpleasesApplet := AppletTag "dumpleases" runDumpleases

end Lutils
