-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils.Posix

@[extern "lu_pidfd_open"] private opaque openPid (pid : UInt32) : IO (Option UInt32)
@[extern "lu_pidfd_send"] private opaque signalPid (fd sig : UInt32) : IO Bool
@[extern "lu_pidfd_close"] private opaque closePid (fd : UInt32) : IO Unit

private def readComm (pid : UInt32) : IO ByteArray := do
  try
    let input ← IO.FS.Handle.mk s!"/proc/{pid}/comm" .read
    input.read 64
  catch _ => return ByteArray.empty

-- Bind the process before reading its name. Reuse of a PID during the lookup
-- cannot redirect the signal to the new process.
private def signalNamed (pid sig : UInt32) (target : ByteArray) : IO Bool := do
  let some fd ← openPid pid | return false
  try
    if (← readComm pid) != target then return false
    signalPid fd sig
  finally
    closePid fd

/-- Compare the entire comm record, including its final newline. Exclude init and self. -/
def signalByName (name : String) (sig : UInt32) : IO Nat := do
  let self ← IO.Process.getPID
  let target := (name ++ "\n").toUTF8
  let mut count := 0
  for entry in ← System.FilePath.readDir "/proc" do
    let some pid := entry.fileName.toNat? | continue
    if pid == self.toNat || pid <= 1 then continue
    if pid > 2147483647 then invalid "invalid PID"
    if ← signalNamed pid.toUInt32 sig target then count := count + 1
  return count

end Lutils.Posix
