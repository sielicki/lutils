-- SPDX-License-Identifier: Apache-2.0
import Lutils.Hexdump.Format
import Lutils.Shared.Cli
import Lutils.Shared.UtilLinuxSize

namespace Lutils
namespace Hexdump

structure Window where
  skip : Nat := 0
  limit : Option Nat := none
  deriving BEq

def Window.selected (w : Window) (size : Nat) : Nat :=
  min (size - w.skip) (w.limit.getD size)

def Window.advance (w : Window) (size : Nat) : Window :=
  { skip := w.skip - size, limit := w.limit.map (· - (size - w.skip)) }

/-- Splitting the input at a file or read boundary cannot change how many
bytes the skip and length options select. -/
theorem Window.selected_add (w : Window) (a b : Nat) :
    w.selected (a + b) = w.selected a + (w.advance a).selected b := by
  obtain ⟨skip, limit⟩ := w
  cases limit <;> simp [selected, advance] <;> omega

structure Query where
  files : List String
  window : Window
  verbose : Bool
  display : Display

private def sizeArg (name raw : String) : Except String Nat :=
  (parseUtilLinuxSize raw).mapError fun reason => s!"failed to parse {name}: '{raw}': {reason}"

open scoped TextApplet in
def parse (args : List String) : Except String Query := do
  let opts ← cli% args ["-C", "--canonical", "-b", "--one-byte-octal", "-x", "--two-bytes-hex",
    "-d", "--two-bytes-decimal", "-v", "--no-squeezing", "-s" : required, "--skip" : required,
    "-n" : required, "--length" : required, "-e" : required, "--format" : required]
  let mut window : Window := {}
  let mut display : Option Display := none
  for (key, raw) in opts.options.reverse do
    match key with
    | "-s" | "--skip" => window := { window with skip := ← sizeArg "offset" raw }
    | "-n" | "--length" => window := { window with limit := some (← sizeArg "length" raw) }
    | _ =>
      if display.isSome then throw "multiple custom formats are unsupported"
      display := some (← custom raw)
  let standard :=
    if opts.has "-C" || opts.has "--canonical" then some (builtin .canonical)
    else if opts.has "-b" || opts.has "--one-byte-octal" then some (builtin .octBytes)
    else if opts.has "-d" || opts.has "--two-bytes-decimal" then some decimal
    else if opts.has "-x" || opts.has "--two-bytes-hex" then some (builtin .hexWords .hexdumpHex)
    else none
  if standard.isSome && display.isSome then throw "cannot combine custom and built-in formats"
  return { files := operandsOrStdin opts.operands, window
           verbose := opts.has "-v" || opts.has "--no-squeezing"
           display := display.getD (standard.getD (builtin .hexWords)) }

#guard (parse ["-s0x10", "-n3", "--length=2", "-d", "--", "-n"]).toOption.any fun q =>
  q.window == ⟨16, some 2⟩ && q.files == ["-n"]
#guard (parse ["-s", "-1"]).toOption.isNone
#guard (parse ["--length"]).toOption.isNone

private structure Rows where
  window : Window
  address : Nat := 0
  pending : ByteArray := ByteArray.empty
  last : ByteArray := ByteArray.empty
  repeated : Bool := false

/-- Keep only the previous complete block and any unfinished block across
input boundaries. The offset includes bytes discarded by `-s`. -/
@[specialize] private def consume [Monad m] (q : Query) (state : Rows)
    (input : ByteArray) (emit : String → m Unit) : m Rows := do
  let skip := min input.size state.window.skip
  let count := state.window.selected input.size
  let data := input.copySlice skip state.pending state.pending.size count false
  let blocks := data.size / q.display.size
  let stop := blocks * q.display.size
  let mut address := state.address + skip
  let mut last := state.last
  let mut repeated := state.repeated
  for block in [:blocks] do
    let i := block * q.display.size
    let row := data.extract i (i + q.display.size)
    if !q.verbose && row == last then
      if !repeated then emit "*\n"
      repeated := true
    else
      emit (q.display.row address row)
      repeated := false
      last := row
    address := address + q.display.size
  let pending := if stop == 0 then data else data.extract stop data.size
  return { window := state.window.advance input.size, address, pending, last, repeated }

private def finish (d : Display) (state : Rows) : String :=
  let tail := if state.pending.isEmpty then "" else d.row state.address state.pending
  let stop := state.address + state.pending.size
  if stop == 0 || d.endWidth == 0 then tail
  else tail ++ Dump.offset (.hex d.endWidth) stop ++ "\n"

private def sample (args : List String) (inputs : List ByteArray) : Option String := do
  let q ← (parse args).toOption
  let emit (s : String) : StateM String Unit := modify (· ++ s)
  let run : StateM String Rows :=
    inputs.foldlM (fun state bytes => consume q state bytes emit) { window := q.window }
  let (state, output) := run.run ""
  return output ++ finish q.display state

#guard sample ["-d"] ["\x01".toUTF8, "\x02".toUTF8] ==
  some ("0000000   00513" ++ TextApplet.spaces 56 ++ "\n0000002\n")
#guard sample ["-s1", "-n3", "-e", "1/1 \"%02x\""] ["aa".toUTF8, "abac".toUTF8] ==
  some "61*\n62"

private def dump (q : Query) : IO Unit := do
  let out ← IO.getStdout
  let chunkSize := ByteChunkSize.sixtyFourKiB.value.toNat
  let mut state : Rows := { window := q.window }
  for file in q.files do
    if state.window.limit == some 0 then break
    let input ← if file == "-" then IO.getStdin else do
      let path : System.FilePath := file
      if (← path.metadata).type == .dir then throw (IO.userError "Is a directory")
      IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk path .read
    while state.window.limit != some 0 do
      let wanted := min chunkSize (state.window.skip + state.window.limit.getD chunkSize)
      let data ← input.read wanted.toUSize
      if data.isEmpty then break
      state ← consume q state data out.putStr
  out.putStr (finish q.display state)
  out.flush

end Hexdump

private def hexdumpUsage : String :=
  "hexdump [-C|-b|-d|-x|-e FORMAT] [-v] [-s OFFSET] [-n LENGTH] [FILE]...\n" ++
  "  --canonical --one-byte-octal --two-bytes-decimal --two-bytes-hex --no-squeezing\n" ++
  "  --skip OFFSET --length LENGTH --format FORMAT (integer, printable and offset units)"

def runHexdump : Applet := TextApplet.run hexdumpUsage fun args => do
  Hexdump.dump (← IO.ofExcept (Hexdump.parse args))
  return exitOk

/-- Standalone entry point for `hexdump`. -/
abbrev HexdumpApplet := AppletTag "hexdump" runHexdump

end Lutils
