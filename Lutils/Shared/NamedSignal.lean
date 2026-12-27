-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils.Posix

@[extern "lu_signal_named"] private opaque signalNamed (pid sig : UInt32)
    (name : @& String) : IO Bool

/-- Use pidfds to recheck a literal name before signaling. Exclude init and self. -/
def signalByName (name : String) (sig : UInt32) : IO Nat := do
  let self ← IO.Process.getPID
  let mut count := 0
  for entry in ← System.FilePath.readDir "/proc" do
    let some pid := entry.fileName.toNat? | continue
    if pid == self.toNat || pid <= 1 then continue
    if ← signalNamed pid.toUInt32 sig name then count := count + 1
  return count

end Lutils.Posix
