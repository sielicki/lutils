/-
`tload [-s NUMBER | --scale NUMBER]` prints a single load snapshot.
The scale gives bar characters per load unit. Zero selects the default of one.
-/
import Lutils.Shared.Linux
import Lutils.Shared.LinuxLoad
import Lutils.Shared.TextApplet
import Lutils.Seq.Main

namespace Lutils

open Linux

def runTload : Applet := linuxApplet "tload [-s NUMBER | --scale NUMBER]" fun args => do
  let opts ← TextApplet.parse args [] ["-s", "--scale"]
  unless opts.operands.isEmpty do usageError
  let defaultScale : Decimal := { value := 1, scale := 0 }
  let mut scale := defaultScale
  for (_, raw) in opts.options.reverse do
    let some d := parseDecimal raw | usageError
    if d.value < 0 then usageError
    scale := if d.value == 0 then defaultScale else d
  for (minutes, avg) in [1, 5, 15].zip (← loads) do
    let some load := parseDecimal avg | throw (IO.userError s!"invalid load: {avg}")
    -- Multiply before truncating so fractional load contributes to the bar.
    let width := load.value.toNat * scale.value.toNat / 10 ^ (load.scale + scale.scale)
    let bar := String.ofList (List.replicate (min width 70) '#')
    IO.println s!"{minutes}m {avg} {bar}"
  return exitOk

abbrev TloadApplet := AppletTag "tload" runTload

end Lutils
