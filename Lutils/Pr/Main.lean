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

private def formFeed := ByteArray.empty.push Ascii.Control.ff.byte

private def printPage (out : IO.FS.Stream) (o : Options) (timestamp title : String)
    (page first : Nat) (lines : Array ByteArray) (forced terminated : Bool) : IO Unit := do
  if o.headers then out.putStr (header o timestamp title page)
  let rows := rowCount lines.size o.columns
  let finalSpacer := o.spaceAfterLastRow lines.size terminated
  for h : row in [:rows] do
    out.write (renderRow o lines first ⟨row, h.2.1⟩)
    if o.doubleSpace && (row + 1 < rows || finalSpacer) then out.putStr "\n"
  if o.headers then
    if o.formFeed then out.write formFeed
    else out.write (ByteArray.mk (Array.replicate (o.footerBlanks rows) Ascii.Control.lf.byte))
  else if forced && !o.omitPagination then out.write formFeed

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
      let skip := skipNewline && byte == Ascii.Control.lf.byte
      skipNewline := false
      if skip then continue
      let forced := byte == Ascii.Control.ff.byte
      if byte != Ascii.Control.lf.byte && !forced then
        line := line.push byte
        continue
      skipNewline := forced
      if forced && full && line.isEmpty then
        full := false
        continue
      if !forced || !line.isEmpty then lines := lines.push line
      line := ByteArray.empty
      full := !forced && lines.size == o.pageCapacity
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
