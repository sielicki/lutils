-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

@[extern "lu_query_timex"] private opaque queryTimex : IO (Array Int)

private def clockStatus (status : Nat) : String := Id.run do
  let names := ["PLL", "PPSFREQ", "PPSTIME", "FFL", "INS", "DEL", "UNSYNC", "FREQHOLD",
                "PPSSIGNAL", "PPSJITTER", "PPSWANDER", "PPSERROR", "CLOCKERR"]
  let active := names.zipIdx.filterMap fun (name, i) =>
    if status.testBit i then some name else none
  return " | ".intercalate active

private def clockState (state : Int) : String :=
  let names := ["clock synchronized", "insert leap second", "delete leap second",
                "leap second in progress", "leap second has occurred", "clock not synchronized"]
  (names[state.toNat]?).getD "error"

def runAdjtimex : Applet := linuxApplet "adjtimex [-q]" fun args => do
  unless args.isEmpty || args == ["-q"] do usageError
  let data ← queryTimex
  if args == ["-q"] then return exitOk
  let [offset, freq, maxError, estError, status, timeConstant, precision, tolerance,
       tick, seconds, fraction, state] := data.toList
    | throw (IO.userError "invalid timex response")
  IO.println "    mode:         0"
  IO.println s!"-o  offset:       {offset} us"
  IO.println s!"-f  freq.adjust:  {freq} (65536 = 1ppm)"
  IO.println s!"    maxerror:     {maxError}"
  IO.println s!"    esterror:     {estError}"
  IO.println s!"    status:       {status} ({clockStatus status.toNat})"
  IO.println s!"-p  timeconstant: {timeConstant}"
  IO.println s!"    precision:    {precision} us"
  IO.println s!"    tolerance:    {tolerance}"
  IO.println s!"-t  tick:         {tick} us"
  IO.println s!"    time.tv_sec:  {seconds}"
  IO.println s!"    time.tv_usec: {fraction}"
  IO.println s!"    return value: {state} ({clockState state})"
  return exitOk

abbrev AdjtimexApplet := AppletTag "adjtimex" runAdjtimex

end Lutils
