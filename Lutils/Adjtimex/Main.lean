-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils
namespace Adjtimex

-- Linux STA_* bit positions in display order. BusyBox spells STA_FLL as FFL.
def flagNames : List (Nat × String) := [
  (0, "PLL"), (1, "PPSFREQ"), (2, "PPSTIME"), (3, "FFL"), (4, "INS"),
  (5, "DEL"), (6, "UNSYNC"), (7, "FREQHOLD"), (8, "PPSSIGNAL"),
  (9, "PPSJITTER"), (10, "PPSWANDER"), (11, "PPSERROR"), (12, "CLOCKERR")]

def activeFlags (status : Nat) : List String :=
  (flagNames.filter (fun flag => status.testBit flag.1)).map Prod.snd

/-- Every displayed flag has a set kernel bit, and no known set bit is omitted. -/
theorem mem_activeFlags (status : Nat) (name : String) :
    name ∈ activeFlags status ↔
      ∃ bit, (bit, name) ∈ flagNames ∧ status.testBit bit = true := by
  unfold activeFlags
  rw [List.mem_map]
  constructor
  · intro h
    obtain ⟨⟨bit, label⟩, member, equal⟩ := h
    change label = name at equal
    subst label
    exact ⟨bit, List.mem_filter.mp member⟩
  · intro h
    obtain ⟨bit, member, isSet⟩ := h
    exact ⟨(bit, name), List.mem_filter.mpr ⟨member, isSet⟩, rfl⟩

private def clockState (state : Int) : String :=
  let names := ["clock synchronized", "insert leap second", "delete leap second",
                "leap second in progress", "leap second has occurred", "clock not synchronized"]
  if state < 0 then "error" else (names[state.toNat]?).getD "error"

/-- Decode the signed fields in the order returned by lu_query_timex. -/
def report : List Int → Option (List String)
  | [offset, freq, maxError, estError, status, timeConstant, precision, tolerance,
     tick, seconds, fraction, state] =>
    let flags := " | ".intercalate (activeFlags status.toNat)
    some [
      "    mode:         0",
      s!"-o  offset:       {offset} us",
      s!"-f  freq.adjust:  {freq} (65536 = 1ppm)",
      s!"    maxerror:     {maxError}",
      s!"    esterror:     {estError}",
      s!"    status:       {status} ({flags})",
      s!"-p  timeconstant: {timeConstant}",
      s!"    precision:    {precision} us",
      s!"    tolerance:    {tolerance}",
      s!"-t  tick:         {tick} us",
      s!"    time.tv_sec:  {seconds}",
      s!"    time.tv_usec: {fraction}",
      s!"    return value: {state} ({clockState state})"]
  | _ => none

/-- A successful decode consumes exactly the native snapshot and includes the mode row. -/
theorem report_shape {fields : List Int} {lines : List String} (h : report fields = some lines) :
    fields.length = 12 ∧ lines.length = 13 := by
  unfold report at h
  split at h
  · cases h
    exact ⟨rfl, rfl⟩
  · contradiction

#guard activeFlags 0 == []
#guard activeFlags (2^20 + 2^12 + 65) == ["PLL", "UNSYNC", "CLOCKERR"]
#guard (report []).isNone
#guard (report (List.replicate 13 0)).isNone
#guard (report [-7, 0, 1, 2, 65, 3, 4, 5, 10000, 6, 7, 5]).any fun lines =>
  lines[1]? == some "-o  offset:       -7 us" &&
  lines[5]? == some "    status:       65 (PLL | UNSYNC)" &&
  lines[12]? == some "    return value: 5 (clock not synchronized)"

end Adjtimex

@[extern "lu_query_timex"] private opaque queryTimex : IO (Array Int)

def runAdjtimex : Applet := Linux.linuxApplet "adjtimex [-q]" fun args => do
  unless args.isEmpty || args == ["-q"] do Linux.usageError
  let data ← queryTimex
  if args == ["-q"] then return exitOk
  let some lines := Adjtimex.report data.toList
    | throw (IO.userError "invalid timex response")
  putStr (unlinesOf lines true)
  return exitOk

abbrev AdjtimexApplet := AppletTag "adjtimex" runAdjtimex

end Lutils
