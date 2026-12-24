/- Configure libc buffering in a child process on Linux. -/
import Lutils.Shared.HeadTail

namespace Lutils

private structure BufferModes where
  input : Option String := none
  output : Option String := none
  error : Option String := none

private def parseBufferSize (s : String) : Option String := do
  let (digits, unit) := s.toList.span Char.isDigit
  let value ← (String.ofList digits).toNat?
  let suffix := String.ofList unit
  let multiplier ← if suffix == "kB" then some 1000 else sizeSuffixMultiplier suffix
  let bytes := value * multiplier
  if bytes > UInt64.size - 1 then none else some (toString bytes)

/-- Stop at the first operand so the child receives all its arguments unchanged. -/
private def parseStdbuf (args : List String) : IO (BufferModes × String × List String) := do
  let mut modes : BufferModes := {}
  let mut rest := args
  while !rest.isEmpty do
    let arg := rest.headD ""
    if arg == "--" then
      rest := rest.drop 1
      break
    if arg == "-" || !arg.startsWith "-" then break
    let names := [("-i", "--input"), ("-o", "--output"), ("-e", "--error")]
    let some (short, long) := names.find? (fun (s, l) =>
        arg.startsWith s || arg == l || arg.startsWith (l ++ "="))
      | throw (IO.userError s!"invalid option '{arg}'")
    rest := rest.drop 1
    let mut value := ""
    if arg == short || arg == long then
      let next :: tail := rest | throw (IO.userError s!"missing argument for '{arg}'")
      value := next
      rest := tail
    else
      value := (arg.drop (if arg.startsWith short then 2 else long.length + 1)).copy
    let mode := if value == "L" && short != "-i" then some "L" else parseBufferSize value
    let some normalized := mode | throw (IO.userError s!"invalid mode '{value}'")
    match short with
    | "-i" => modes := { modes with input := some normalized }
    | "-o" => modes := { modes with output := some normalized }
    | _ => modes := { modes with error := some normalized }
  if modes.input.isNone && modes.output.isNone && modes.error.isNone then
    throw (IO.userError "you must specify a buffering mode option")
  let cmd :: tail := rest | throw (IO.userError "missing operand")
  return (modes, cmd, tail)

/-- Look only in system installation directories, independent of PATH and cwd. -/
private def stdbufLibrary : IO String := do
  if System.Platform.isLinux then
    for dir in ["/usr/libexec/coreutils", "/usr/lib/coreutils", "/usr/lib64/coreutils",
                "/usr/lib/x86_64-linux-gnu/coreutils", "/usr/lib/aarch64-linux-gnu/coreutils"] do
      let path : System.FilePath := dir ++ "/libstdbuf.so"
      if let .ok md ← path.metadata.toBaseIO then
        if md.type == .file then return path.toString
  throw (IO.userError "system libstdbuf.so is unavailable")

private def runBuffered (prog : String) (modes : BufferModes) (cmd : String)
    (args : List String) : IO UInt32 := do
  let helper ← stdbufLibrary
  let inherited := (← IO.getEnv "LD_PRELOAD").getD ""
  let preload := if inherited.isEmpty then helper else inherited ++ ":" ++ helper
  let env := #[("LD_PRELOAD", some preload), ("_STDBUF_I", modes.input),
               ("_STDBUF_O", modes.output), ("_STDBUF_E", modes.error)]
  try
    let child ← IO.Process.spawn { cmd, args := args.toArray, env }
    child.wait
  catch e =>
    reportFileError prog cmd e
    if let .noFileOrDirectory .. := e then return 127
    return 126

def runStdbuf : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "stdbuf [-i MODE] [-o MODE] [-e MODE] COMMAND [ARG]..."
      (args.take 1) then return code
  try
    let (modes, cmd, tail) ← parseStdbuf args
    runBuffered prog modes cmd tail
  catch e =>
    reportError prog (describeError e)
    return 125

/-- Multicall registration for `stdbuf`. -/
abbrev StdbufApplet := AppletTag "stdbuf" runStdbuf

end Lutils
