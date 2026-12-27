-- SPDX-License-Identifier: Apache-2.0
/- chmod utility. -/
import Batteries.Data.Except
import Lutils.Shared.Mode
import Lutils.Shared.Posix
import Lutils.Shared.Walk

namespace Lutils

namespace Chmod

structure Request where
  recursive : Bool
  paths : List String
  spec : Mode.Spec

def isRecursive (arg : String) : Bool := arg == "-R" || arg == "--recursive"

/-- A symbolic mode can start with a dash. Check only the paths before `--`
for unsupported options, and validate the mode before touching any file. -/
def parse (args : List String) : Except String Request :=
  let (opts, literal) := splitDoubleDash args
  let operands := opts.filter (not ∘ isRecursive)
  match operands ++ literal with
  | [] => .error "missing mode"
  | [_] => .error "missing file operand"
  | mode :: path :: rest =>
    if operands.tail.any (fun a => a.startsWith "-" && a != "-") then
      .error "unsupported option"
    else Request.mk (opts.any isRecursive) (path :: rest) <$> Mode.parse mode

/-- Only recursion flags before the terminator are removed. The first remaining
word determines the mode and every following word is a path, in order. -/
theorem parse_ok (args : List String) (req : Request) (h : parse args = .ok req) :
    let (opts, literal) := splitDoubleDash args
    req.recursive = opts.any isRecursive ∧ req.paths ≠ [] ∧
      ∃ mode, opts.filter (not ∘ isRecursive) ++ literal = mode :: req.paths ∧
        Mode.parse mode = .ok req.spec := by
  cases parts : splitDoubleDash args with
  | mk opts literal =>
    simp only [parse, parts] at h
    split at h
    · contradiction
    · contradiction
    next mode _ _ operands =>
      split at h
      · contradiction
      · cases parsed : Mode.parse mode <;> rw [parsed] at h <;> cases h
        exact ⟨rfl, by simp, mode, operands, parsed⟩

#guard (Request.paths <$> parse ["-R"]) = .error "missing mode"
#guard (Request.paths <$> parse ["888"]) = .error "missing file operand"
#guard (Request.paths <$> parse ["888", "file", "-Q"]) = .error "unsupported option"
#guard (Request.paths <$> parse ["888", "--", "-Q"]) = .error "invalid octal mode"
#guard (Request.paths <$> parse ["--", "a+!", "-R"]) = .error "invalid symbolic mode"
#guard (Request.recursive <$> parse ["u+x", "file", "-R"]) = .ok true
#guard match parse ["--", "640", "-R", "--", "--help"] with
  | .ok req => !req.recursive && req.paths == ["-R", "--", "--help"] &&
      req.spec.apply 0 0 false == 0o640
  | _ => false
#guard match parse ["-w", "one", "--recursive", "-", "--", "-Q"] with
  | .ok req => req.recursive && req.paths == ["one", "-", "-Q"] &&
      req.spec.apply 0o666 0o022 false == 0o466
  | _ => false

end Chmod

open Posix

@[extern "lu_permission_bits"] private opaque permissionBits (path : @& String) : IO UInt32
@[extern "lu_current_umask"] private opaque currentMask : IO UInt32

def runChmod : Applet := command "chmod [-R] MODE FILE..." fun args => do
  let ⟨recursive, paths, spec⟩ ← IO.ofExcept (Chmod.parse args)
  let mask := (← currentMask).toNat
  let apply := fun (path : System.FilePath) (dir : Bool) => do
    let old := (← permissionBits path.toString).toNat
    let bits := spec.apply old mask dir
    setMode path.toString bits.toUInt32
  for path in paths do
    let root : System.FilePath := path
    if recursive then
      walkEntries root fun file md => do
        if md.type != .symlink then apply file (md.type == .dir)
        else if file == root then apply file (← file.isDir)
    else apply root (← root.isDir)

/-- Standalone entry point for `chmod`. -/
abbrev ChmodApplet := AppletTag "chmod" runChmod

end Lutils
