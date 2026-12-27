-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Xattr

namespace Lutils

/-- Archive mode suppresses user-attribute diagnostics. Preserving all warns
on failures, while an explicit xattr request makes preservation mandatory. -/
inductive CopyXattrs where
  | skip | archive | all | required
  deriving BEq

namespace CopyXattrs

/-- Archive and "all" requests never relax an explicit preservation requirement.
Once archive mode suppresses optional diagnostics, "all" keeps them suppressed. -/
def includeAll (policy : CopyXattrs) (archive : Bool) : CopyXattrs :=
  if policy == .required then .required
  else if archive || policy == .archive then .archive
  else .all

#guard includeAll .skip false == .all
#guard includeAll .all true == .archive
#guard includeAll .archive false == .archive
#guard includeAll .required false == .required && includeAll .required true == .required

-- The kernel lists NUL-delimited byte strings. Neither names nor values need
-- to be UTF-8, and an empty value must still create an attribute.
private def splitNames (raw : ByteArray) : Except String (List ByteArray) := do
  let mut names : List ByteArray := []
  let mut name := ByteArray.empty
  for byte in raw do
    if byte == 0 then
      names := name :: names
      name := ByteArray.empty
    else name := name.push byte
  unless name.isEmpty do throw "unterminated extended attribute name"
  return names.reverse

/-- Limit ordinary attribute copying to the user namespace. Security labels,
capabilities and filesystem-internal attributes need their own policies. -/
def userNames (names : List ByteArray) : List ByteArray :=
  names.filter fun name => name.data.toList.take 5 == "user.".toUTF8.data.toList

theorem userNames_prefix (names : List ByteArray) (name : ByteArray) (h : name ∈ userNames names) :
    ∃ suffix, name.data.toList = "user.".toUTF8.data.toList ++ suffix := by
  have head : name.data.toList.take 5 = "user.".toUTF8.data.toList :=
    beq_iff_eq.mp (List.mem_filter.mp h).2
  exact ⟨name.data.toList.drop 5, by rw [← head, List.take_append_drop]⟩

#guard
  let key := "user.".toUTF8.push 255
  let data := "security.capability\x00".toUTF8 ++ key.push 0 ++ "system.posix_acl_access\x00".toUTF8
  ((splitNames data).toOption.map userNames) == some [key]
#guard (splitNames "user.unfinished".toUTF8).toOption.isNone

private def attempt (policy : CopyXattrs) (prog dest : String) (action : IO Unit) : IO Unit := do
  try action
  catch e =>
    match policy with
    | .required => throw e
    | .all => reportError prog s!"preserving extended attributes for '{dest}': {describeError e}"
    | _ => pure ()

/-- Transfer one value at a time while the destination is still writable. -/
def copy (policy : CopyXattrs) (prog dest : String) (input output : UInt32) : IO Unit := do
  if policy == .skip then return
  attempt policy prog dest do
    match ← Xattr.readFd input none with
    | .error reason => if policy == .required then throw (IO.userError reason)
    | .ok raw =>
      for key in userNames (← IO.ofExcept (splitNames raw)) do
        attempt policy prog dest do
          let data ← IO.ofExcept (← Xattr.readFd input (some key))
          if let .error reason ← Xattr.writeFd output key (some data) then
            if policy == .required then throw (IO.userError reason)

-- Setting the numeric mode alone would retain stale named permissions.
-- Remove inherited entries too when the source has no corresponding ACL.
private def copyAcl (input output : UInt32) (key : ByteArray) : IO Unit := do
  let source := (← Xattr.readFd input (some key)).toOption
  if let .error reason ← Xattr.writeFd output key source then
    if source.isSome then throw (IO.userError reason)

def copyAcls (input output : UInt32) (directory : Bool) : IO Unit := do
  copyAcl input output "system.posix_acl_access".toUTF8
  if directory then copyAcl input output "system.posix_acl_default".toUTF8

end CopyXattrs
end Lutils
