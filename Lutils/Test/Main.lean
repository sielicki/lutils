-- SPDX-License-Identifier: Apache-2.0
/- test utility implementation. -/
import Batteries.Data.Except
import Lutils.Shared.Accounts
import Lutils.Shared.Common
import Lutils.Shared.FileStat

namespace Lutils
namespace Test

inductive FileOp where
  | directory | regular | symlink | nonempty | present
  deriving DecidableEq

def FileOp.matches (op : FileOp) (md : IO.FS.Metadata) : Bool :=
  match op with
  | .directory => md.type == .dir
  | .regular => md.type == .file
  | .symlink => md.type == .symlink
  | .nonempty => md.byteSize > 0
  | .present => true

inductive IdentityOp where
  | owner | group | sameAs (other : String)
  deriving DecidableEq

def sameFile (a b : FileStat) : Bool :=
  a.device == b.device && a.inode == b.inode

theorem sameFile_trans (a b c : FileStat) (ab : sameFile a b) (bc : sameFile b c) :
    sameFile a c := by
  simp [sameFile] at ab bc ⊢
  exact ⟨ab.1.trans bc.1, ab.2.trans bc.2⟩

#guard
  let a : FileStat := ⟨1, 42, 0o100644, 1, 2, 3, 0, 0, 0, none⟩
  sameFile a { a with links := 2 } && !sameFile a { a with device := 2 } &&
    !sameFile a { a with inode := 43 }

/-- Only file predicates need to wait for a lookup. Their expected result
includes any leading negations, even when the lookup fails. -/
inductive Predicate where
  | value (result : Bool)
  | file (op : FileOp) (path : String) (expected : Bool)
  | identity (op : IdentityOp) (path : String) (expected : Bool)
  | newer (left right : String) (expected : Bool)
  deriving DecidableEq

def Predicate.negate : Predicate → Predicate
  | .value b => .value (!b)
  | .file op path b => .file op path (!b)
  | .identity op path b => .identity op path (!b)
  | .newer a b expected => .newer a b (!expected)

private def unary (op s : String) : Except String Predicate :=
  match op with
  | "-z" => .ok (.value s.isEmpty)
  | "-n" => .ok (.value (!s.isEmpty))
  | "-d" => .ok (.file .directory s true)
  | "-e" => .ok (.file .present s true)
  | "-f" => .ok (.file .regular s true)
  | "-h" | "-L" => .ok (.file .symlink s true)
  | "-s" => .ok (.file .nonempty s true)
  | "-O" => .ok (.identity .owner s true)
  | "-G" => .ok (.identity .group s true)
  | _ => .error s!"unknown predicate: '{op}'"

private def intRelation? : String → Option (Int → Int → Bool)
  | "-eq" => some (· == ·)
  | "-ne" => some (· != ·)
  | "-lt" => some fun x y => decide (x < y)
  | "-le" => some fun x y => decide (x ≤ y)
  | "-gt" => some fun x y => decide (x > y)
  | "-ge" => some fun x y => decide (x ≥ y)
  | _ => none

private def threeArgs (a op b : String) : Except String Predicate := do
  match op with
  | "=" | "==" => return .value (a == b)
  | "!=" => return .value (a != b)
  | "-nt" => return .newer a b true
  | "-ot" => return .newer b a true
  | "-ef" => return .identity (.sameAs b) a true
  | _ =>
    -- With a binary operator the leading `!` is an operand.
    let rel := intRelation? op
    if rel.isNone && a == "!" && op.startsWith "-" then
      return (← unary op b).negate
    let some x := a.toInt? | throw s!"integer expected: '{a}'"
    let some y := b.toInt? | throw s!"integer expected: '{b}'"
    let some test := rel | throw s!"unknown operator: '{op}'"
    return .value (test x y)

def evaluate : List String → Except String Predicate
  | [] => .ok (.value false)
  | [s] => .ok (.value (!s.isEmpty))
  | [a, op, b] => threeArgs a op b
  | "!" :: rest => Predicate.negate <$> evaluate rest
  | [op, s] => unary op s
  | _ => .error "invalid expression"

/-- Once there are at least three operands, two more leading negations
preserve the result, pending file lookups, and diagnostics. -/
theorem double_negation (a op b : String) (rest : List String) :
    evaluate ("!" :: "!" :: a :: op :: b :: rest) = evaluate (a :: op :: b :: rest) := by
  change (Predicate.negate <$> (Predicate.negate <$> evaluate (a :: op :: b :: rest))) = _
  cases evaluate (a :: op :: b :: rest) with
  | error => rfl
  | ok p =>
    have h : p.negate.negate = p := by cases p <;> simp [Predicate.negate]
    exact congrArg Except.ok h

#guard evaluate ["!"] = .ok (.value true)
#guard evaluate ["!", "=", "!"] = .ok (.value true)
#guard evaluate ["!", "-z", "abc"] = .ok (.value true)
#guard evaluate ["!", "-L", "broken"] = .ok (.file .symlink "broken" false)
#guard evaluate ["!", "-nt", "old"] = .ok (.newer "!" "old" true)
#guard evaluate ["!", "-ef", "link"] = .ok (.identity (.sameAs "link") "!" true)
#guard evaluate ["!", "a", "-ef", "b"] = .ok (.identity (.sameAs "b") "a" false)
#guard evaluate ["!", "-O", "file"] = .ok (.identity .owner "file" false)
#guard evaluate ["-G", "file"] = .ok (.identity .group "file" true)
#guard evaluate ["!", "new", "-ot", "old"] = .ok (.newer "old" "new" false)
#guard evaluate ["-8", "-gt", "-7"] = .ok (.value false)
#guard evaluate ["!", "-Q", "x"] = .error "unknown predicate: '-Q'"
#guard evaluate ["!", "-eq", "1"] = .error "integer expected: '!'"
#guard evaluate ["1", "?", "bad"] = .error "integer expected: 'bad'"
#guard evaluate ["1", "?", "2"] = .error "unknown operator: '?'"

private def isNewerFile (a b : System.FilePath) : IO Bool := do
  let .ok lhs ← a.metadata.toBaseIO | return false
  let .ok rhs ← b.metadata.toBaseIO | return true
  return compare lhs.modified rhs.modified == .gt

-- Follow links for all three operators. Missing targets never match,
-- even when both operands are the same dangling link.
private def checkIdentity (op : IdentityOp) (path : String) : IO Bool := do
  let .ok info ← (FileStat.read path true).toBaseIO | return false
  match op with
  | .owner => return info.uid == (← Posix.effectiveUid).toNat
  | .group => return info.gid == (← Posix.effectiveGid).toNat
  | .sameAs other =>
    let .ok rhs ← (FileStat.read other true).toBaseIO | return false
    return sameFile info rhs

def Predicate.run : Predicate → IO Bool
  | .value b => pure b
  | .newer a b expected => do return (← isNewerFile a b) == expected
  | .identity op path expected => do return (← checkIdentity op path) == expected
  | .file op s expected => do
    let path : System.FilePath := s
    let .ok md ← (if op = .symlink then path.symlinkMetadata else path.metadata).toBaseIO
      | return !expected
    return op.matches md == expected

end Test

/-- Evaluate string, integer and file predicates, including modification times,
file identity and ownership by the effective user or group. -/
def runTest : Applet := fun prog args => do
  match Test.evaluate args with
  | .ok predicate => return if ← predicate.run then exitOk else exitFail
  | .error msg =>
    reportError prog msg
    return exitUsage

/-- Standalone entry point for `test`. -/
abbrev TestApplet := AppletTag "test" runTest

end Lutils
