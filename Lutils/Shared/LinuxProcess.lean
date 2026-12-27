-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils.Linux

structure ProcessRow where
  pid : Nat
  name : String
  state : String
  ppid : String
  uid : String
  rss : Nat

def parseProcessRow (pid : Nat) (info : List String) : Except String ProcessRow := do
  let name ← requireField info "Name"
  let state := (wordsOf (← requireField info "State")).headD "?"
  let ppid ← requireField info "PPid"
  let uid := (wordsOf (← requireField info "Uid")).headD "?"
  let rss := (parseCounter info "VmRSS").toOption.getD 0
  .ok { pid, name, state, ppid, uid, rss }

/-- A row requires all four identity and state fields. Only RSS is optional. -/
theorem parseProcessRow_iff (pid : Nat) (info : List String) (row : ProcessRow) :
    parseProcessRow pid info = .ok row ↔
      pid = row.pid ∧ field? info "Name" = some row.name ∧
      (field? info "State").map (fun s => (wordsOf s).headD "?") = some row.state ∧
      field? info "PPid" = some row.ppid ∧
      (field? info "Uid").map (fun s => (wordsOf s).headD "?") = some row.uid ∧
      ((field? info "VmRSS").bind fun s => ((wordsOf s).headD "").toNat?).getD 0 = row.rss := by
  rw [← parseCounter_toOption]
  cases row
  unfold parseProcessRow requireField
  cases field? info "Name"
  · simp [Bind.bind, Except.bind]
  cases field? info "State"
  · simp [Bind.bind, Except.bind]
  cases field? info "PPid"
  · simp [Bind.bind, Except.bind]
  cases field? info "Uid" <;> simp [Bind.bind, Except.bind]

def processRow (pid : Nat) : IO ProcessRow := do
  IO.ofExcept (parseProcessRow pid (← rows s!"/proc/{pid}/status"))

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

#guard (parseProcessRow 9 ["Name: job: a", "Name: other", "State: S (sleeping)",
  "Uid: 42 0 0 0", "PPid: 3", "VmRSS: 27 kB"]).toOption.map processColumns ==
    some "9 3 42 S 27 job: a"
#guard (parseProcessRow 1 ["Name: init", "State:", "PPid: 0", "Uid:"]).toOption.map
  processColumns == some "1 0 ? ? 0 init"
#guard (parseProcessRow 2 ["Name: task", "State: R", "PPid: 1", "Uid: 0",
  "VmRSS: bad kB"]).toOption.map (·.rss) == some 0
#guard [[], ["Name:"], ["Name:", "State:"], ["Name:", "State:", "PPid:"]].map (fun info =>
  match parseProcessRow 1 info with
  | .error msg => msg
  | .ok _ => "") ==
    ["missing field: Name", "missing field: State", "missing field: PPid", "missing field: Uid"]

end Lutils.Linux
