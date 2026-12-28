-- SPDX-License-Identifier: Apache-2.0
/- Cat utility implementation. -/
import Lutils.Shared.Caret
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
  numbering : CatNumbering := .none
  squeeze : Bool := false
  showEnds : Bool := false
  showTabs : Bool := false
  showNonprinting : Bool := false

private def CatOptions.plain (opts : CatOptions) : Bool :=
  opts.numbering == .none && !opts.squeeze && !opts.showEnds && !opts.showTabs && !opts.showNonprinting

private structure CatState where
  lineNo : Nat := 1
  atStart : Bool := true
  prevBlank : Bool := false
  pendingCR : Bool := false

@[extern "lu_cat_feeds_output"] private opaque feedsOutput
    (handle : @& Option IO.FS.Handle) : IO Bool

private def checkCatInput (handle : Option IO.FS.Handle) : IO Unit := do
  if ← feedsOutput handle then throw (IO.userError "input file is output file")

/-- Check the same open file we will read, even if its path is replaced. -/
private def catOpen (path : String) : IO IO.FS.Stream := do
  if path == "-" then
    checkCatInput none
    return ← IO.getStdin
  let handle ← IO.FS.Handle.mk path .read
  checkCatInput (some handle)
  return IO.FS.Stream.ofHandle handle

private def lineNumberWidth : Nat := 6

/-- File and read boundaries can split a line, a run of blanks, or even a CRLF. -/
private def catChunk (opts : CatOptions) (state : CatState) (input : ByteArray) :
    CatState × ByteArray := Id.run do
  let mut lineNo := state.lineNo
  let mut atStart := state.atStart
  let mut prevBlank := state.prevBlank
  let mut pendingCR := state.pendingCR
  let mut out := ByteArray.empty
  for byte in input do
    let newline := byte == Ascii.Control.lf.byte
    if pendingCR then
      out := if newline then Caret.append out Ascii.Control.cr.byte else out.push Ascii.Control.cr.byte
      pendingCR := false
    if atStart then
      if newline && opts.squeeze && prevBlank then continue
      prevBlank := newline
      if opts.numbering == .all || (opts.numbering == .nonblank && !newline) then
        out := out.fastAppend (padLeft lineNumberWidth ' ' (toString lineNo)).toUTF8
        out := out.push Ascii.Control.ht.byte
        lineNo := lineNo + 1
    atStart := newline
    if newline then
      if opts.showEnds then out := out.push '$'.toNat.toUInt8
      out := out.push byte
    else if byte == Ascii.Control.cr.byte && opts.showEnds && !opts.showNonprinting then
      pendingCR := true
    else if byte == Ascii.Control.ht.byte then
      out := if opts.showTabs then Caret.append out byte else out.push byte
    else if opts.showNonprinting then
      out := Caret.append out byte
    else
      out := out.push byte
  return (⟨lineNo, atStart, prevBlank, pendingCR⟩, out)

#guard (catChunk { showNonprinting := true } {} "\t\n\r".toUTF8).2 == "\t\n^M".toUTF8
#guard (catChunk { showTabs := true, showEnds := true } {} "\t\r\n".toUTF8).2 == "^I^M$\n".toUTF8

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

private def CatOptions.flag (opts : CatOptions) : Char → Except String CatOptions
  | 'n' => .ok { opts with numbering := opts.numbering.enableAll }
  | 'b' => .ok { opts with numbering := .nonblank }
  | 's' => .ok { opts with squeeze := true }
  | 'E' => .ok { opts with showEnds := true }
  | 'T' => .ok { opts with showTabs := true }
  | 'A' => .ok { opts with showEnds := true, showTabs := true, showNonprinting := true }
  | 'e' => .ok { opts with showEnds := true, showNonprinting := true }
  | 't' => .ok { opts with showTabs := true, showNonprinting := true }
  | 'u' => .ok opts  -- accepted and ignored, as in GNU
  | 'v' => .ok { opts with showNonprinting := true }
  | c => .error s!"invalid option -- '{c}'"

/-- Expanding -A anywhere in a group preserves both the options and the first error. -/
private theorem CatOptions.showAll_eq (opts : CatOptions) (before after : List Char) :
    (before ++ 'A' :: after).foldlM CatOptions.flag opts =
      (before ++ 'v' :: 'E' :: 'T' :: after).foldlM CatOptions.flag opts := by
  induction before generalizing opts with
  | nil => rfl
  | cons _ _ ih => simp only [List.cons_append, List.foldlM_cons, ih]

private inductive CatAction where
  | help
  | version
  | copy (opts : CatOptions) (files : List String)

/-- Process meta options in order so an earlier invalid flag still wins. -/
private def parseCat (args : List String) : Except String CatAction := do
  let (before, positional) := splitDoubleDash args
  let mut opts : CatOptions := {}
  let mut filesRev : List String := []
  for arg in before do
    if arg == "-" || !arg.startsWith "-" then
      filesRev := arg :: filesRev
    else if arg.startsWith "--" then
      match ← catLongFlag arg with
      | 'h' => return .help
      | 'V' => return .version
      | flag => opts ← opts.flag flag
    else
      opts ← arg.toList.tail.foldlM CatOptions.flag opts
  return .copy opts (filesRev.reverse ++ positional)

#guard match parseCat ["first", "--number-n", "-", "-nsE", "--", "--help"] with
  | .ok (.copy opts files) =>
    let (state, first) := catChunk opts {} "a\r".toUTF8
    let (state, middle) := catChunk opts state "\n\n".toUTF8
    let (_, last) := catChunk opts state "\nb".toUTF8
    files == ["first", "-", "--help"] && first == "     1\ta".toUTF8 &&
      middle == "^M$\n$\n".toUTF8 && last == "     2\tb".toUTF8
  | _ => false
#guard match parseCat ["-u", "--", "-A"] with
  | .ok (.copy opts files) => opts.plain && files == ["-A"]
  | _ => false
#guard match parseCat ["-n", "-b", "--number"] with
  | .ok (.copy opts _) => opts.numbering == .nonblank
  | _ => false
#guard match parseCat ["-nh", "--version"] with
  | .error msg => msg == "invalid option -- 'h'"
  | _ => false
#guard match parseCat ["--he", "--bogus"] with
  | .ok .help => true
  | _ => false

private def catFiles (prog : String) (opts : CatOptions) (files : List String) : IO UInt32 := do
  let plain := opts.plain
  let mut status := exitOk
  let mut state : CatState := {}
  let chunk : ByteChunkSize := .sixtyFourKiB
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
      writeStdout (ByteArray.empty.push Ascii.Control.cr.byte)
    catch e =>
      if isBrokenPipe e then return exitOk
      reportError prog (describeError e)
      return exitFail
  return status

/-- Concatenate byte streams with optional formatting. -/
def runCat : Applet := fun prog args =>
  match parseCat args with
  | .ok .help => helpAndExit prog "cat [OPTION]... [FILE]..."
  | .ok .version => versionAndExit prog
  | .ok (.copy opts files) => catFiles prog opts files
  | .error message => catUsageError prog message

/-- Standalone entry point for `cat`. -/
abbrev CatApplet := AppletTag "cat" runCat

end Lutils
