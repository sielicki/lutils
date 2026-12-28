-- SPDX-License-Identifier: Apache-2.0
import Lutils.Pr.Layout
import Lutils.Shared.Calendar
import Lutils.Shared.LocalTime

namespace Lutils

@[extern "lu_mtime"] private opaque modificationTime (file : @& String) : IO Int64

private def prTimestamp (file : String) : IO String := do
  let seconds ← if file == "-" then Int.toInt64 <$> Calendar.now else modificationTime file
  return (← LocalTime.ofSeconds seconds).render

namespace Pr

private def printPage (out : IO.FS.Stream) (o : Options) (timestamp title : String)
    (page first : Nat) (lines : Array ByteArray) (forced terminated : Bool) : IO Unit := do
  if o.headers then out.putStr (header o timestamp title page)
  let rows := rowCount lines.size o.columns
  for h : row in [:rows] do
    out.write (renderRow o lines first ⟨row, h.2.1⟩)
    -- A partial last row or an unterminated line ends unpaginated output
    -- immediately. A complete, newline-terminated input row gets its spacer.
    if o.doubleSpace && (o.headers || row + 1 < rows || lines.size == o.rows * o.columns ||
        (terminated && (o.columns == 1 || o.across) && lines.size % o.columns == 0)) then
      out.putStr "\n"
  if o.headers then
    if o.formFeed then out.putStr "\x0c"
    else
      let blanks := (o.rows - rows) * (if o.doubleSpace then 2 else 1) + footerLines
      out.write (ByteArray.mk (Array.replicate blanks 10))
  else if forced && !o.omitPagination then out.putStr "\x0c"

/-- Hold one page for balanced columns. A form feed ends the current
line and page, and absorbs one following newline even across reads. -/
def printFile (o : Options) (file : String) : IO Unit := do
  let timestamp ← if o.headers then prTimestamp file else pure ""
  let title := o.title.getD (if file == "-" then "" else file)
  let input ← operandChunkReader file .sixtyFourKiB
  let out ← IO.getStdout
  let mut page := 1
  let mut first := 1
  let mut lines := #[]
  let mut line := ByteArray.empty
  let mut skipNewline := false
  let mut full := false
  repeat
    let chunk ← input
    if chunk.isEmpty then break
    for byte in chunk do
      let skip := skipNewline && byte == 10
      skipNewline := false
      if skip then continue
      if byte != 10 && byte != 12 then
        line := line.push byte
        continue
      let forced := byte == 12
      skipNewline := forced
      if forced && full && line.isEmpty then
        full := false
        continue
      if !forced || !line.isEmpty then lines := lines.push line
      line := ByteArray.empty
      full := !forced && lines.size == o.rows * o.columns
      if full || forced then
        printPage out o timestamp title page first lines forced (!forced)
        first := first + lines.size
        page := page + 1
        lines := #[]
  let terminated := line.isEmpty
  if !terminated then lines := lines.push line
  if !lines.isEmpty then printPage out o timestamp title page first lines false terminated
  out.flush

end Pr

def runPr : Applet :=
    TextApplet.run "pr [-tTadfn] [-COLUMNS] [-s[SEP]] [-w WIDTH] [-o MARGIN] [-l LENGTH] [-h TITLE] [FILE]..." fun args => do
  let opts ← IO.ofExcept (Pr.parse args)
  for file in operandsOrStdin opts.files do Pr.printFile opts file
  return exitOk

/-- Standalone entry point for `pr`. -/
abbrev PrApplet := AppletTag "pr" runPr

end Lutils
