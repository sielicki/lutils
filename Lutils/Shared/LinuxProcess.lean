-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils.Linux

structure ProcessRow where
  pid : Nat
  name : String
  state : String
  ppid : String
  uid : String
  rss : Nat

def processRow (pid : Nat) : IO ProcessRow := do
  let info ← rows s!"/proc/{pid}/status"
  let name ← field info "Name"
  let state := (wordsOf (← field info "State")).headD "?"
  let ppid ← field info "PPid"
  let uid := (wordsOf (← field info "Uid")).headD "?"
  let rss := ((wordsOf ((field? info "VmRSS").getD "0")).headD "0").toNat?.getD 0
  return { pid, name, state, ppid, uid, rss }

def processes : IO (List ProcessRow) := do
  let ids := (← entries "/proc").filterMap String.toNat?
  let mut result := #[]
  for id in ids.mergeSort do
    -- Tasks can exit or become inaccessible while walking procfs.
    if let .ok row ← (processRow id).toBaseIO then result := result.push row
  return result.toList

def processColumns (row : ProcessRow) : String :=
  s!"{row.pid} {row.ppid} {row.uid} {row.state} {row.rss} {row.name}"

def processHeader := "PID PPID UID S RSS_KiB COMMAND"

end Lutils.Linux
