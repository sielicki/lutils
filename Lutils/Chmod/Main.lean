-- SPDX-License-Identifier: Apache-2.0
/- chmod utility. -/
import Batteries.Data.Except
import Lutils.Find.Listing
import Lutils.Shared.Filesystem
import Lutils.Shared.Mode
import Lutils.Shared.PathQuote
import Lutils.Shared.Posix
import Lutils.Shared.Walk

namespace Lutils
namespace Chmod

inductive Reporting where
  | quiet | changes | verbose
  deriving BEq, DecidableEq

inductive Source where
  | mode (spec : Mode.Spec)
  | reference (file : String)

structure Request where
  recursive : Bool
  reporting : Reporting
  paths : List String
  source : Source

structure Options where
  recursive : Bool := false
  reporting : Reporting := .quiet
  reference : Option String := none
  operands : List String := []

/-- Only consume a cluster if every letter is a flag. In particular, `-w`
must reach the symbolic mode parser. The last reporting option wins. -/
private def flag? (opts : Options) (arg : String) : Option Options := do
  match arg with
  | "--recursive" => return { opts with recursive := true }
  | "--verbose" => return { opts with reporting := .verbose }
  | "--changes" => return { opts with reporting := .changes }
  | _ =>
    guard (arg.startsWith "-" && arg != "-")
    let mut result := opts
    for c in arg.toList.tail do
      match c with
      | 'R' => result := { result with recursive := true }
      | 'c' => result := { result with reporting := .changes }
      | 'v' => result := { result with reporting := .verbose }
      | _ => none
    return result

/-- A separate reference argument consumes the next word even if it is `--`.
Only check for unsupported options among paths before the terminator. -/
def scan (args : List String) : Except String Options :=
  go {} args
where
  finish (opts : Options) (literal : List String) : Except String Options :=
    let words := opts.operands.reverse
    let paths := if opts.reference.isSome then words else words.tail
    if paths.any (fun a => a.startsWith "-" && a != "-") then .error "unsupported option"
    else .ok { opts with operands := words ++ literal }
  go (opts : Options) : List String → Except String Options
    | [] => finish opts []
    | "--" :: rest => finish opts rest
    | ["--reference"] => .error "missing value for --reference"
    | "--reference" :: file :: rest => go { opts with reference := some file } rest
    | arg :: rest =>
      if arg.startsWith "--reference=" then
        go { opts with reference := some (arg.drop "--reference=".length).copy } rest
      else if let some next := flag? opts arg then go next rest
      else go { opts with operands := arg :: opts.operands } rest

def parse (args : List String) : Except String Request :=
  match scan args with
  | .error e => .error e
  | .ok opts =>
    match opts.reference, opts.operands with
    | none, [] => .error "missing mode"
    | none, [_] | some _, [] => .error "missing file operand"
    | some ref, path :: paths => .ok ⟨opts.recursive, opts.reporting, path :: paths, .reference ref⟩
    | none, mode :: path :: paths =>
      (fun spec => ⟨opts.recursive, opts.reporting, path :: paths, .mode spec⟩) <$> Mode.parse mode

/-- A reference leaves every operand as a path. Otherwise exactly one operand
has been consumed and checked by the mode parser before any file is touched. -/
theorem parse_ok (args : List String) (req : Request) (h : parse args = .ok req) :
    ∃ opts, scan args = .ok opts ∧ req.recursive = opts.recursive ∧
      req.reporting = opts.reporting ∧ req.paths ≠ [] ∧
      match req.source with
      | .reference file => opts.reference = some file ∧ opts.operands = req.paths
      | .mode spec => opts.reference = none ∧
          ∃ raw, opts.operands = raw :: req.paths ∧ Mode.parse raw = .ok spec := by
  cases scanned : scan args with
  | error e => simp [parse, scanned] at h
  | ok opts =>
    refine ⟨opts, rfl, ?_⟩
    simp only [parse, scanned] at h
    split at h <;> try contradiction
    next file path paths href words =>
      cases h
      exact ⟨rfl, rfl, by simp, href, words⟩
    next mode path paths href words =>
      cases parsed : Mode.parse mode <;> rw [parsed] at h <;> cases h
      exact ⟨rfl, rfl, by simp, href, mode, words, parsed⟩

#guard (Request.paths <$> parse ["-R"]) = .error "missing mode"
#guard (Request.paths <$> parse ["888"]) = .error "missing file operand"
#guard (Request.paths <$> parse ["888", "file", "-Q"]) = .error "unsupported option"
#guard (Request.paths <$> parse ["888", "--", "-Q"]) = .error "invalid octal mode"
#guard (Request.paths <$> parse ["--", "a+!", "-R"]) = .error "invalid symbolic mode"
#guard (Request.recursive <$> parse ["u+x", "file", "-R"]) = .ok true
#guard match parse ["--", "640", "-R", "--", "--help"] with
  | .ok ⟨false, _, paths, .mode spec⟩ => paths == ["-R", "--", "--help"] &&
      spec.apply 0 0 false == 0o640
  | _ => false
#guard match parse ["-w", "one", "--recursive", "-", "--", "-Q"] with
  | .ok ⟨true, _, paths, .mode spec⟩ => paths == ["one", "-", "-Q"] &&
      spec.apply 0o666 0o022 false == 0o466
  | _ => false
#guard match parse ["-Rvc", "--reference", "--", "one", "--", "-v"] with
  | .ok ⟨true, .changes, ["one", "-v"], .reference "--"⟩ => true
  | _ => false
#guard (Request.paths <$> parse ["--reference=src"]) = .error "missing file operand"
#guard (Request.paths <$> parse ["--reference"]) = .error "missing value for --reference"
#guard (Request.reporting <$> parse ["--changes", "600", "dst", "--verbose"]) = .ok .verbose

private def describe (bits : Nat) : String :=
  let octal := padLeft 4 '0' (String.ofList (Nat.toDigits 8 bits))
  s!"{octal} ({(Find.modeText bits).drop 1})"

def report? (level : Reporting) (path : String) (unicode : Bool) (old new : Nat) : Option String :=
  if level = .quiet ∨ (level = .changes ∧ old = new) then none
  else
    let name := shellQuotePath path unicode
    if old == new then some s!"mode of {name} retained as {describe old}"
    else some s!"mode of {name} changed from {describe old} to {describe new}"

theorem report_changes_iff (path : String) (unicode : Bool) (old new : Nat) :
    (report? .changes path unicode old new).isSome = true ↔ old ≠ new := by
  by_cases h : old = new <;> simp [report?, h]

#guard_proofs parse_ok, report_changes_iff

#guard report? .verbose "dst" false 0o640 0o600 ==
  some "mode of 'dst' changed from 0640 (rw-r-----) to 0600 (rw-------)"
#guard report? .verbose "dst" false 0o7644 0o7644 ==
  some "mode of 'dst' retained as 7644 (rwSr-Sr-T)"
#guard report? .changes "dst" false 0o644 0o644 == none

private def Source.resolve (source : Source) (unicode : Bool) : IO Mode.Spec := do
  match source with
  | .mode spec => return spec
  | .reference path =>
    try
      -- A reference specifies all bits, including the directory set-ID bits.
      return .numeric (← FileStat.read path true).permissions false
    catch e =>
      throw (IO.userError s!"failed to get attributes of {shellQuotePath path unicode}: {describeError e}")

private def change (spec : Mode.Spec) (mask : Nat) (level : Reporting) (unicode : Bool)
    (path : String) : IO Unit := do
  let st ← try FileStat.read path true catch e =>
    let name := shellQuotePath path unicode
    if level == .verbose then IO.println s!"{name} could not be accessed"
    throw (IO.userError s!"cannot access {name}: {describeError e}")
  let old := st.permissions
  let bits := spec.apply old mask (FileStat.kind st.mode == 'd')
  try Posix.setMode path bits.toUInt32 catch e =>
    let name := shellQuotePath path unicode
    if level == .verbose then
      IO.println s!"failed to change mode of {name} from {describe old} to {describe bits}"
    throw (IO.userError s!"changing permissions of {name}: {describeError e}")
  if level == .quiet then return
  -- The kernel can silently clear special bits, so report the result it kept.
  let actual ← if bits &&& 0o7000 == 0 then pure bits else
    FileStat.permissions <$> FileStat.read path true
  if let some line := report? level path unicode old actual then IO.println line

end Chmod

def runChmod : Applet := fun prog args => do
  let usage := "chmod [-Rcv] (MODE | --reference=FILE) FILE..."
  if let some code ← handleMetaFlags prog usage (args.take 1) then return code
  try
    let req ← IO.ofExcept (Chmod.parse args)
    let unicode ← unicodeLocale
    let spec ← req.source.resolve unicode
    let mask := (← Filesystem.currentMask).toNat
    let apply := Chmod.change spec mask req.reporting unicode
    let mut status := exitOk
    for path in req.paths do
      try
        if req.recursive then
          let root : System.FilePath := path
          walkEntries root fun file md => do
            if md.type != .symlink || file == root then apply file.toString
            else if req.reporting == .verbose then
              let name := shellQuotePath file.toString unicode
              IO.println s!"neither symbolic link {name} nor referent has been changed"
        else apply path
      catch e =>
        reportError prog (describeError e)
        status := exitFail
    return status
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `chmod`. -/
abbrev ChmodApplet := AppletTag "chmod" runChmod

end Lutils
