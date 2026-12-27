-- SPDX-License-Identifier: Apache-2.0
/- Cat utility implementation. -/
import Lutils.Shared.Common

namespace Lutils

inductive CatNumbering where
  | none
  | all
  | nonblank
  deriving BEq

/-- `-b` takes precedence over `-n`, regardless of their order. -/
def CatNumbering.enableAll : CatNumbering → CatNumbering
  | .none => .all
  | mode => mode

private structure CatOptions where
  numbering : CatNumbering
  squeeze : Bool
  showEnds : Bool
  showTabs : Bool
  showNonprinting : Bool

private structure CatState where
  lineNo : Nat := 1
  atStart : Bool := true
  prevBlank : Bool := false
  pendingCR : Bool := false

@[extern "lu_cat_check_input"] private opaque checkCatInput
    (handle : @& Option IO.FS.Handle) : IO Unit

/-- Check the same open file we will read, even if its path is replaced. -/
private def catOpen (path : String) : IO IO.FS.Stream := do
  if path == "-" then
    checkCatInput none
    return ← IO.getStdin
  let handle ← IO.FS.Handle.mk path .read
  checkCatInput (some handle)
  return IO.FS.Stream.ofHandle handle

/-- Render a byte in cat -v notation. Tabs and newlines are handled by the caller. -/
private def catVisible (output : ByteArray) (byte : UInt8) : ByteArray :=
  let (out, low) := if byte >= 128 then
      ((output.push 77).push 45, byte - 128) -- M-
    else (output, byte)
  if low < 32 then (out.push 94).push (low + 64)
  else if low == 127 then (out.push 94).push 63 -- ^?
  else out.push low

/-- File and read boundaries can split a line, a run of blanks, or even a CRLF. -/
private def catChunk (opts : CatOptions) (state : CatState) (input : ByteArray) :
    CatState × ByteArray := Id.run do
  let mut lineNo := state.lineNo
  let mut atStart := state.atStart
  let mut prevBlank := state.prevBlank
  let mut pendingCR := state.pendingCR
  let mut out := ByteArray.empty
  for byte in input do
    let newline := byte == 10
    if pendingCR then
      out := if newline then (out.push 94).push 77 else out.push 13
      pendingCR := false
    if atStart then
      if newline && opts.squeeze && prevBlank then continue
      prevBlank := newline
      if opts.numbering == .all || (opts.numbering == .nonblank && !newline) then
        out := out.fastAppend (padLeft 6 ' ' (toString lineNo)).toUTF8
        out := out.push 9
        lineNo := lineNo + 1
    atStart := newline
    if newline then
      if opts.showEnds then out := out.push 36
      out := out.push 10
    else if byte == 13 && opts.showEnds && !opts.showNonprinting then
      pendingCR := true
    else if byte == 9 then
      out := if opts.showTabs then (out.push 94).push 73 else out.push byte
    else if opts.showNonprinting then
      out := catVisible out byte
    else
      out := out.push byte
  return (⟨lineNo, atStart, prevBlank, pendingCR⟩, out)

private def catUsageError (prog message : String) : IO UInt32 := do
  reportError prog message
  IO.eprintln s!"Try '{prog} --help' for more information."
  return exitFail

/-- Resolve unique prefixes in GNU diagnostic order. An exact name such as
`--number` wins even when it also prefixes another option. -/
private def catLongFlag (arg : String) : Except String Char := do
  let options := [("--number-nonblank", 'b'), ("--number", 'n'), ("--squeeze-blank", 's'),
                  ("--show-nonprinting", 'v'), ("--show-ends", 'E'), ("--show-tabs", 'T'),
                  ("--show-all", 'A'), ("--help", 'h'), ("--version", 'V')]
  let name := (arg.splitOn "=").headD arg
  let choices := options.filter (fun opt => opt.1.startsWith name)
  let (full, flag) ← match choices.find? (fun opt => opt.1 == name), choices with
    | some opt, _ | none, [opt] => pure opt
    | none, [] => throw s!"unrecognized option '{arg}'"
    | none, _ => do
        let names := " ".intercalate (choices.map fun opt => s!"'{opt.1}'")
        throw s!"option '{arg}' is ambiguous; possibilities: {names}"
  if name != arg then throw s!"option '{full}' doesn't allow an argument"
  return flag

/-- Concatenate byte streams with optional formatting. -/
def runCat : Applet := fun prog args => do
  let (before, positional) := splitDoubleDash args
  let mut numbering := CatNumbering.none
  let mut squeeze := false
  let mut showEnds := false
  let mut showTabs := false
  let mut showNonprinting := false
  let mut filesRev : List String := []
  for a in before do
    if a == "-" || !a.startsWith "-" then
      filesRev := a :: filesRev
    else
      let mut flags := a.toList.drop 1
      if a.startsWith "--" then
        match catLongFlag a with
        | .error message => return ← catUsageError prog message
        | .ok 'h' => return ← helpAndExit prog "cat [OPTION]... [FILE]..."
        | .ok 'V' => return ← versionAndExit prog
        | .ok flag => flags := [flag]
      for c in flags do
        match c with
        | 'n' => numbering := numbering.enableAll
        | 'b' => numbering := .nonblank
        | 's' => squeeze := true
        | 'E' => showEnds := true
        | 'T' => showTabs := true
        | 'A' => do showEnds := true; showTabs := true; showNonprinting := true
        | 'e' => do showEnds := true; showNonprinting := true
        | 't' => do showTabs := true; showNonprinting := true
        | 'u' => pure ()  -- accepted and ignored, as in GNU
        | 'v' => showNonprinting := true
        | _ => return ← catUsageError prog s!"invalid option -- '{c}'"
  let files := filesRev.reverse ++ positional
  let plain := numbering == .none && !squeeze && !showEnds && !showTabs && !showNonprinting
  let opts : CatOptions := ⟨numbering, squeeze, showEnds, showTabs, showNonprinting⟩
  let mut status := exitOk
  let mut state : CatState := {}
  let chunk : ByteChunkSize := ⟨64 * 1024, by native_decide⟩
  for file in operandsOrStdin files do
    try
      let input ← catOpen file
      -- Give the shared runner the checked stream without reopening the path.
      if plain then
        IO.withStdin input <| runByteStream "-" ByteChunkSize.fourMiB ByteStreamTransducer.identity
      else
        let transducer : ByteStreamTransducer CatState CatState :=
          { initial := state
            step := catChunk opts
            finish := fun current => (ByteArray.empty, current) }
        state ← IO.withStdin input <| runByteStream "-" chunk transducer
    catch e =>
      if isBrokenPipe e then return exitOk
      reportFileError prog file e
      status := exitFail
  if state.pendingCR then
    try
      writeStdout (ByteArray.empty.push 13)
    catch e =>
      if isBrokenPipe e then return exitOk
      reportError prog (describeError e)
      return exitFail
  return status

/-- Standalone entry point for `cat`. -/
abbrev CatApplet := AppletTag "cat" runCat

end Lutils
