-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Filesystem
import Lutils.Shared.PathQuote

namespace Lutils.Readlink

inductive Mode where
  | raw | canonical | existing | missing
  deriving BEq

structure Options where
  mode : Mode := .raw
  verbose : Bool := false
  noNewline : Bool := false
  zero : Bool := false

private def flag (opts : Options) : Char → Except String Options
  | 'f' => .ok { opts with mode := .canonical }
  | 'e' => .ok { opts with mode := .existing }
  | 'm' => .ok { opts with mode := .missing }
  | 'n' => .ok { opts with noNewline := true }
  | 'z' => .ok { opts with zero := true }
  | 'q' | 's' => .ok { opts with verbose := false }
  | 'v' => .ok { opts with verbose := true }
  | c => .error s!"invalid option -- '{c}'"

private def option (opts : Options) (arg : String) : Except String Options :=
  match arg with
  | "--canonicalize" => flag opts 'f'
  | "--canonicalize-existing" => flag opts 'e'
  | "--canonicalize-missing" => flag opts 'm'
  | "--no-newline" => flag opts 'n'
  | "--zero" => flag opts 'z'
  | "--quiet" | "--silent" => flag opts 'q'
  | "--verbose" => flag opts 'v'
  | _ =>
    if arg.startsWith "--" then .error s!"unrecognized option '{arg}'"
    else arg.toList.tail.foldlM flag opts

def parse (args : List String) (posix : Bool := false) : Except String (Options × List String) := do
  let (opts, paths) ← go {} [] args
  if paths.isEmpty then throw "missing operand"
  return ({ opts with verbose := opts.verbose || posix }, paths)
where
  go (opts : Options) (rev : List String) : List String → Except String (Options × List String)
    | [] => .ok (opts, rev.reverse)
    | "--" :: rest => .ok (opts, rev.reverse ++ rest)
    | arg :: rest => do
      if arg.startsWith "-" && arg != "-" then
        go (← option opts arg) rev rest
      else if posix then return (opts, arg :: rest)
      else go opts (arg :: rev) rest

/-- The operand count determines the delimiter before any lookup can fail. -/
def terminator (opts : Options) (paths : List String) : Option UInt8 :=
  if opts.noNewline = true ∧ paths.length = 1 then none else some (if opts.zero then 0 else 10)

def record (term : Option UInt8) (bytes : ByteArray) : ByteArray :=
  match term with
  | none => bytes
  | some byte => bytes.push byte

theorem record_size_iff (opts : Options) (paths : List String) (bytes : ByteArray) :
    (record (terminator opts paths) bytes).size = bytes.size ↔
      opts.noNewline = true ∧ paths.length = 1 := by
  unfold terminator
  split
  · simp_all [record]
  · simp_all [record, ByteArray.size_push]

#guard match parse ["-nvz", "link", "--silent", "--", "-v"] with
  | .ok (opts, paths) => !opts.verbose && paths == ["link", "-v"] && terminator opts paths == some 0
  | _ => false
#guard match parse ["--no-newline", "-qv", "--zero", "link"] with
  | .ok (opts, paths) => opts.verbose && terminator opts paths == none
  | _ => false

private def parts (path : String) : List String :=
  (path.splitOn "/").filter (!·.isEmpty)

/-- Expand a link before processing its suffix. A missing leaf is permitted by
-f only if there are no more components in the link or its callers. -/
private def canonical (path : String) (missing : Bool) : IO System.FilePath := do
  let mut dir ← if path.startsWith "/" then pure (System.FilePath.mk "/") else IO.Process.getCurrentDir
  let mut pending := parts path
  let mut links : List (System.FilePath × List String) := []
  repeat
    let part :: rest := pending |
      let (_, suffix) :: outer := links | break
      links := outer
      pending := suffix
      continue
    pending := rest
    if part == "." then continue
    if part == ".." then
      dir := dir.parent.getD dir
      continue
    let next := dir / part
    match ← next.symlinkMetadata.toBaseIO with
    | .error e =>
      unless missing do
        let .noFileOrDirectory .. := e | throw e
        unless rest.isEmpty && links.all (·.2.isEmpty) do throw e
    | .ok md =>
      if md.type == .symlink then
        if links.any (·.1 == next) then
          unless missing do throw (IO.userError "Too many levels of symbolic links")
        else
          let some target := String.fromUTF8? (← Filesystem.readLinkBytes next.toString)
            | throw (IO.userError "invalid UTF-8 symbolic link target")
          links := (next, rest) :: links
          if target.startsWith "/" then dir := "/"
          pending := parts target
          continue
      else if !missing && md.type != .dir && (!rest.isEmpty || links.any (!·.2.isEmpty)) then
        throw (IO.userError "Not a directory")
    dir := next
  return dir

def lookup (mode : Mode) (path : String) : IO ByteArray := do
  if mode == .raw then return ← Filesystem.readLinkBytes path
  if path.isEmpty then throw (IO.userError "No such file or directory")
  let resolved ← if mode == .existing then IO.FS.realPath path else canonical path (mode == .missing)
  return resolved.toString.toUTF8

def diagnosticName (path : String) (unicode : Bool) : String :=
  let special := fun c : Char =>
    c.toNat < 32 || (c.toNat ≥ 127 && (!unicode || c.toNat < 160)) ||
      " !\"$&'()*:;<=>?[\\^`|".contains c
  if path.isEmpty || path.startsWith '#' || path.startsWith '~' || path == "{" || path == "}" ||
      path.toList.any special then shellQuotePath path unicode
  else path

def reason : IO.Error → String
  | .inappropriateType _ 20 _ => "Not a directory"
  | .invalidArgument _ 36 _ => "File name too long"
  | .invalidArgument _ 40 _ => "Too many levels of symbolic links"
  | e => describeError e

def run (prog : String) (opts : Options) (paths : List String) : IO UInt32 := do
  let term := terminator opts paths
  if opts.noNewline && term.isSome then
    reportError prog "ignoring --no-newline with multiple arguments"
  let unicode ← if opts.verbose then unicodeLocale else pure false
  let mut status := exitOk
  for path in paths do
    match ← (lookup opts.mode path).toBaseIO with
    | .error e =>
      status := exitFail
      if opts.verbose then
        let name := diagnosticName path unicode
        reportError prog s!"{name}: {reason e}"
    | .ok bytes =>
      try writeStdout (record term bytes)
      catch e =>
        if !isBrokenPipe e then reportError prog (describeError e)
        return exitFail
  return status

end Lutils.Readlink

namespace Lutils

def runReadlink : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "readlink [OPTION]... FILE..." args then return code
  match Readlink.parse args (← IO.getEnv "POSIXLY_CORRECT").isSome with
  | .ok (opts, paths) => Readlink.run prog opts paths
  | .error message =>
    reportError prog message
    IO.eprintln s!"Try '{prog} --help' for more information."
    return exitFail

abbrev ReadlinkApplet := AppletTag "readlink" runReadlink

end Lutils
