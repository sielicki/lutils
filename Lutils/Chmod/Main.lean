-- SPDX-License-Identifier: Apache-2.0
/- chmod utility. -/
import Lutils.Shared.Mode
import Lutils.Shared.Posix
import Lutils.Shared.Walk

namespace Lutils

open Posix

@[extern "lu_permission_bits"] private opaque permissionBits (path : @& String) : IO UInt32
@[extern "lu_current_umask"] private opaque currentMask : IO UInt32

def runChmod : Applet := command "chmod [-R] MODE FILE..." fun args => do
  let (opts, literal) := splitDoubleDash args
  let recursive := opts.any (fun a => a == "-R" || a == "--recursive")
  let operands := opts.filter (fun a => a != "-R" && a != "--recursive")
  let mode :: paths := operands ++ literal | invalid "missing mode"
  if paths.isEmpty then invalid "missing file operand"
  if (operands.drop 1).any (fun a => a.startsWith "-" && a != "-") then
    invalid "unsupported option"
  let spec ← IO.ofExcept (Mode.parse mode)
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
