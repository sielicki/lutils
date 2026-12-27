-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils
namespace Blockdev

-- Constructor order matches lu_blockdev. No write requests cross this boundary.
inductive Ioctl where
  | bytes | sectorSize | readOnly
  deriving BEq

def Ioctl.name : Ioctl → String
  | .bytes => "BLKGETSIZE64"
  | .sectorSize => "BLKSSZGET"
  | .readOnly => "BLKROGET"

@[extern "lu_blockdev"] private opaque ioctl (request : Ioctl) (allowImage : Bool)
    (path : @& String) : IO UInt64

inductive Query where
  | sectors
  | raw (request : Ioctl)
  deriving BEq

def parse (args : List String) : Except String (Query × List String) := do
  let arg :: devices := args | throw "not enough arguments\nTry 'blockdev --help' for more information."
  let query ← match arg with
    | "--getsize64" => pure (Query.raw .bytes)
    | "--getsz" => pure Query.sectors
    | "--getss" => pure (Query.raw .sectorSize)
    | "--getro" => pure (Query.raw .readOnly)
    | _ => throw "unsupported query"
  let (before, after) := splitDoubleDash devices
  if before.any (fun p => p.startsWith "-" && p != "-") then throw "unsupported option"
  if before.isEmpty && after.isEmpty then
    throw "no device specified\nTry 'blockdev --help' for more information."
  return (query, before ++ after)

/-- --getsz counts whole 512-byte sectors regardless of the logical sector size. -/
def sectors (bytes : Nat) : Nat := bytes / 512

theorem sectors_bounds (bytes : Nat) :
    sectors bytes * 512 ≤ bytes ∧ bytes < (sectors bytes + 1) * 512 := by
  unfold sectors
  omega

#guard (parse ["--getsz", "image", "--", "-file"]).toOption == some (.sectors, ["image", "-file"])
#guard (parse ["--getro", "-file"]).toOption.isNone
#guard (parse ["--getss", "dev"]).toOption == some (.raw .sectorSize, ["dev"])
#guard sectors 1535 == 2
#guard sectors (512 * 4294967299) == 4294967299

private def read (query : Query) (path : String) : IO String := do
  try
    match query with
    | .sectors => return toString (sectors (← ioctl .bytes true path).toNat)
    | .raw op => return toString (← ioctl op false path).toInt64
  catch e =>
    match e with
    | .otherError _ message =>
      match query with
      | .sectors => Posix.invalid "could not get device size"
      | .raw op => Posix.invalid s!"ioctl error on {op.name}: {message}"
    | _ => Posix.invalid s!"cannot open {path}: {describeError e}"

end Blockdev

def runBlockdev : Applet := Posix.command "blockdev --getsize64|--getsz|--getss|--getro DEVICE..." fun args => do
  let (query, devices) ← IO.ofExcept (Blockdev.parse args)
  unless System.Platform.isLinux do Posix.invalid "requires Linux block device ioctls"
  for path in devices do IO.println (← Blockdev.read query path)

/-- Standalone entry point for `blockdev`. -/
abbrev BlockdevApplet := AppletTag "blockdev" runBlockdev

end Lutils
