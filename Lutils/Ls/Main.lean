-- SPDX-License-Identifier: Apache-2.0
/- Directory listing shared by ls, dir and vdir. -/
import Lutils.Ls.Format
import Lutils.Shared.Accounts
import Lutils.Shared.Filesystem

namespace Lutils
namespace Ls

open System (FilePath)

/-- A plain directory listing needs no per-entry stat calls. -/
private def needsStat (o : LsOpts) : Bool :=
  o.format == .long || o.format == .compact || o.indicator != .none || o.recursive ||
    o.groupDirs || o.sortBy == .time || o.sortBy == .size

/-- By default only command-line links to directories are followed, and
classification, detailed output or -d suppress even that exception. -/
private def inspectEntry (o : LsOpts) (operand : Bool) (name : String) (path : FilePath) :
    IO LsEntry := do
  if !operand && !needsStat o then return { name, path }
  let follow := o.follow == .always || (operand && o.follow == .arguments)
  let st ← FileStat.snapshot path.toString follow
  if operand && !follow && !o.directory && o.indicator != .classify &&
      o.format != .long && o.format != .compact && FileStat.kind st.info.mode == 'l' then
    if let .ok target ← (FileStat.snapshot path.toString true).toBaseIO then
      if FileStat.kind target.info.mode == 'd' then return ⟨name, path, some target⟩
  return ⟨name, path, some st⟩

private def collect (prog : String) (opts : LsOpts) (operands : Bool)
    (paths : List (String × FilePath)) : IO (List LsEntry × UInt32) := do
  let mut result := []
  let mut status := exitOk
  for (name, path) in paths do
    match ← (inspectEntry opts operands name path).toBaseIO with
    | .ok entry => result := entry :: result
    | .error e =>
      reportError prog s!"cannot access {shellQuotePath path.toString true}: {describeError e}"
      status := if operands then exitUsage else exitFail
      if !operands then result := { name, path } :: result
  return (orderEntries opts result.reverse, status)

private def longName (opts : LsOpts) (tty : Bool) (e : LsEntry) (info : FileStat) :
    IO String := do
  if FileStat.kind info.mode != 'l' then return e.display opts tty
  let target := decodeLossy (← Filesystem.readLinkBytes e.path.toString)
  let mut suffix := ""
  if opts.indicator != .none then
    if let .ok dest ← (FileStat.read e.path.toString true).toBaseIO then
      suffix := classifySuffix opts.indicator dest.mode
  return opts.display tty e.name ++ " -> " ++ opts.display tty target ++ suffix

private def longRow (opts : LsOpts) (tty : Bool) (now : Int) (e : LsEntry) : IO LongRow := do
  let some st := e.stat
    | return ⟨"??????????", "?", "?", "?", "?", "           ?", opts.display tty e.name⟩
  let info := st.info
  let owner ← Posix.userName info.uid.toUInt32
  let group ← Posix.groupName info.gid.toUInt32
  let time ← LocalTime.ofSeconds info.modified.toInt64
  let size := match FileStat.kind info.mode, info.rdev with
    | 'c', some (major, minor) | 'b', some (major, minor) => s!"{major}, {minor}"
    | _, _ => toString info.size
  return ⟨Find.modeText info.mode, toString info.links, owner, group, size,
    stamp time (now - info.modified), ← longName opts tty e info⟩

private def printEntries (opts : LsOpts) (tty : Bool) (width : Nat)
    (entries : List LsEntry) (directory : Bool) : IO Unit := do
  let sep := if opts.zero then "\x00" else "\n"
  if opts.format == .long then
    if directory then
      let blocks := entries.foldl (fun n e => n + ((e.stat.map (·.info.blocks)).getD 0)) 0
      let posix := (← IO.getEnv "POSIXLY_CORRECT").isSome
      putStr (s!"total {Find.listingBlocks posix blocks}" ++ sep)
    let now ← Calendar.now
    let rows ← entries.mapM (longRow opts tty now)
    for line in longLines rows do IO.print (line ++ sep)
  else if opts.format == .compact then
    for entry in entries do
      if let some st := entry.stat then
        let m := st.info
        IO.print (s!"{m.links}\t{m.size}\t{m.modified}\t{entry.display opts tty}" ++ sep)
  else if opts.format == .columns && !opts.zero then
    putStr (formatColumns (entries.map (·.display opts tty)) width)
  else
    for entry in entries do IO.print (entry.display opts tty ++ sep)

private partial def listDir (prog : String) (opts : LsOpts) (tty : Bool) (width : Nat)
    (dir : LsEntry) (showHeader : Bool) (ancestors : List (Nat × Nat)) : IO UInt32 := do
  let path := dir.path
  let mut parents := ancestors
  if opts.recursive then
    if let some st := dir.stat then
      let id := (st.info.device, st.info.inode)
      if ancestors.contains id then
        reportError prog s!"{path}: not listing already-listed directory"
        return exitUsage
      parents := id :: ancestors
  try
    let raw ← path.readDir
    -- Even with --zero, directory headings and section breaks end in newlines.
    if showHeader then putStr (opts.display tty path.toString ++ ":\n")
    let mut paths : List (String × FilePath) := []
    if opts.all then
      -- With -H the operand can be a symlink, but "." is the opened directory.
      if opts.visible "." then paths := (".", path / ".") :: paths
      if opts.visible ".." then paths := ("..", path / "..") :: paths
    for entry in raw do
      if opts.visible entry.fileName then paths := (entry.fileName, entry.path) :: paths
    let (entries, code) ← collect prog opts false paths.reverse
    printEntries opts tty width entries true
    let mut status := code
    if opts.recursive then
      for child in entries do
        if child.isDir && child.name != "." && child.name != ".." then
          putStr "\n"
          let result ← listDir prog opts tty width child true parents
          status := max result status
    return status
  catch e =>
    reportFileError prog path.toString e
    return exitFail

private def defaultTerminalWidth : Nat := 80

private def listPaths (prog : String) (opts : LsOpts) (tty : Bool) : IO UInt32 := do
  let files := if opts.files.isEmpty then ["."] else opts.files
  let width := ((← IO.getEnv "COLUMNS").bind String.toNat?).getD defaultTerminalWidth
  let paths := files.map fun name => (name, System.FilePath.mk name)
  let (entries, code) ← collect prog opts true paths
  let (dirs, others) := entries.partition fun e => !opts.directory && e.isDir
  if !others.isEmpty then printEntries opts tty width others false
  let mut status := code
  let mut separate := !others.isEmpty
  for dir in dirs do
    if separate then putStr "\n"
    separate := true
    let result ← listDir prog opts tty width dir (files.length > 1 || opts.recursive) []
    status := max status result
  return status

def run (defaultFormat : LsFormat) : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog s!"{prog} [OPTION]... [FILE]..." args then return code
  match parseLs args with
  | .error (.invalidOption name) =>
    reportError prog s!"invalid option -- '{name}'"
    IO.eprintln s!"Usage: {prog} [OPTION]... [FILE]..."
    return exitFail
  | .ok opts =>
    let tty ← (← IO.getStdout).isTty
    let format := if opts.format != .auto then opts.format
      else if defaultFormat != .auto then defaultFormat
      else if tty then .columns else .one
    listPaths prog { opts with format } tty

end Ls

def runLs : Applet := Ls.run .auto

/-- Standalone entry point for `ls`. -/
abbrev LsApplet := AppletTag "ls" runLs

end Lutils
