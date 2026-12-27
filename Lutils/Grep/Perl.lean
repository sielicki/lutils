import Lutils.Shared.Common

namespace Lutils.GrepPerl

private opaque PatternImpl : NonemptyType.{0}
def Pattern := PatternImpl.type
instance : Nonempty Pattern := PatternImpl.property

@[extern "grep_pcre_compile"] private opaque compileBytes (pattern : @& ByteArray)
    (ignoreCase : Bool) : IO Pattern
@[extern "grep_pcre_find"] private opaque findBytes (regex : @& Pattern) (line : @& ByteArray)
    (start : USize) (nonempty : Bool) : IO (Array Nat)

/-- Compile once before opening inputs. Noncapturing wrappers preserve
back-reference numbering when applying line or word constraints. -/
def compile (pattern : ByteArray) (ignoreCase wholeLine wholeWord : Bool) : IO Pattern := do
  let source := if wholeLine then
      "\\A(?:".toUTF8 ++ pattern ++ ")\\z".toUTF8
    else if wholeWord then
      "(?<!\\w)(?:".toUTF8 ++ pattern ++ ")(?!\\w)".toUTF8
    else pattern
  compileBytes source ignoreCase

def find (regex : Pattern) (line : ByteArray) (start : Nat) (nonempty : Bool) :
    IO (Option (Nat × Nat)) := do
  let bounds ← findBytes regex line start.toUSize nonempty
  match bounds.toList with
  | [] => return none
  | [a, b] => return some (a, b)
  | _ => throw (IO.userError "invalid PCRE2 offsets")

end Lutils.GrepPerl
