-- SPDX-License-Identifier: Apache-2.0
/-
Usage: kill [-s SIGNAL | --signal SIGNAL | -SIGNAL] PID...
       kill -l|--list [NAME|NUMBER|STATUS]
List standard Linux signals or translate a name, number or shell exit status.
-/
import Lutils.Shared.Posix
import Lutils.Shared.Signals

namespace Lutils

namespace Kill

def signalNumber? (raw : String) : Option Nat :=
  -- SIG is a prefix for names only. In particular SIG9 must never send KILL.
  if let some n := raw.toNat? then
    if n ≤ 64 then some n else none
  else
    let name := raw.toUpper
    let key := if name.startsWith "SIG" then (name.drop 3).copy else name
    Signals.table.lookup key

private def signalHelp : String :=
  let rows := Signals.table ++ [("RTMIN", 34), ("RTMAX", 64)]
  "\n".intercalate (rows.map fun (name, n) =>
    padLeft 2 ' ' (toString n) ++ " " ++ name ++ String.ofList (List.replicate (8 - name.length) ' '))

def listedName? (n : Nat) : Option String :=
  match if 128 ≤ n then n - 128 else n with
  | 0 => none
  | i + 1 => Signals.names[i]?

/-- A standard signal and its shell exit status name the same entry. -/
theorem listedName_status (i : Nat) (hi : i < Signals.names.length) :
    listedName? (i + 1) = some Signals.names[i] ∧
    listedName? (i + 1 + 128) = some Signals.names[i] := by
  have fits : Signals.names.length < 128 := by decide
  have small : ¬ 128 ≤ i + 1 := by omega
  have large : 128 ≤ i + 1 + 128 := by omega
  unfold listedName?
  rw [ite_eq_right small, ite_eq_left large, Nat.add_sub_cancel]
  simp [hi]

private def listSignal? (raw : String) : Option String :=
  match raw.toNat? with
  | some n => listedName? n
  | none => toString <$> signalNumber? raw

inductive Plan where
  | print (line : String)
  | send (signal : UInt32) (targets : List UInt32)
  deriving DecidableEq

private def parseSend (args : List String) : Except String Plan := do
  let (raw, ids, explicitSignal) ← match args with
    | [] | ["-s"] | ["--signal"] => throw "not enough arguments"
    | "-s" :: raw :: ids | "--signal" :: raw :: ids => pure (raw, ids, true)
    | flag :: ids =>
      if flag.startsWith "-" then pure ((flag.drop 1).copy, ids, false)
      else pure ("TERM", args, false)
  let some sig := signalNumber? raw
    | if explicitSignal then throw s!"unknown signal {raw}; valid signals:\n{signalHelp}"
      else throw s!"invalid signal name or number: {raw}"
  if ids.isEmpty then throw "not enough arguments"
  return .send sig.toUInt32 (← ids.mapM Posix.parseProcessId)

def parse (args : List String) : Except String Plan :=
  match args with
  | "-l" :: rest | "--list" :: rest =>
    match rest with
    | [] => .ok (.print (" ".intercalate Signals.names))
    | [arg] =>
      match listSignal? arg with
      | some line => .ok (.print line)
      | none => .error "unknown signal"
    | _ => .error "expected at most one signal"
  | _ => parseSend args

#guard parse ["-l", "137"] = .ok (.print "KILL")
#guard parse ["--list", "sigpoll"] = .ok (.print "29")
#guard parse ["-l", "128"] = .error "unknown signal"
#guard parse ["-l", "SIG9"] = .error "unknown signal"
#guard parse ["-l", "bad", "2"] = .error "expected at most one signal"
#guard parse ["7", "3"] = .ok (.send 15 [7, 3])
#guard parse ["--signal", "sigterm", "7"] = .ok (.send 15 [7])
#guard parse ["-0", "1"] = .ok (.send 0 [1])
#guard parse ["-64", "7"] = .ok (.send 64 [7])
#guard parse ["-65"] = .error "invalid signal name or number: 65"
#guard parse ["-SIG9", "7"] = .error "invalid signal name or number: SIG9"
#guard parse ["-s", "SIG9"] = .error s!"unknown signal SIG9; valid signals:\n{signalHelp}"
#guard parse ["-s", "TERM"] = .error "not enough arguments"
#guard parse ["-TERM", "7", "bad"] = .error "expected a positive PID"

end Kill

def runKill : Applet :=
  Posix.command "kill [-s SIGNAL | --signal SIGNAL | -SIGNAL] PID...\n       kill -l|--list [NAME|NUMBER|STATUS]" fun args => do
    match ← IO.ofExcept (Kill.parse args) with
    | .print line => IO.println line
    | .send sig pids => for pid in pids do Posix.sendSignal pid sig

/-- Standalone entry point for `kill`. -/
abbrev KillApplet := AppletTag "kill" runKill

end Lutils
