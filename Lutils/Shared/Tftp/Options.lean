-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Tftp.Wire

namespace Lutils.Tftp

-- RFC 1350 default and RFC 2348 negotiated block sizes.
def defaultBlockBytes : Nat := 512
def minBlockBytes : Nat := 8
abbrev BlockSize := {n : Nat // minBlockBytes ≤ n ∧ n ≤ maxBlockBytes}

-- RFC 2349 timeout interval.
def minTimeoutSeconds : Nat := 1
def maxTimeoutSeconds : Nat := 255
abbrev Seconds := {n : Nat // minTimeoutSeconds ≤ n ∧ n ≤ maxTimeoutSeconds}

structure Settings where
  block : BlockSize := ⟨defaultBlockBytes, by decide⟩
  timeout : Option Seconds := none
  size : Option Nat := none
  deriving BEq

def blockSize (n : Nat) : Option BlockSize :=
  if h : minBlockBytes ≤ n ∧ n ≤ maxBlockBytes then some ⟨n, h⟩ else none

def seconds (n : Nat) : Option Seconds :=
  if h : minTimeoutSeconds ≤ n ∧ n ≤ maxTimeoutSeconds then some ⟨n, h⟩ else none

theorem blockSize_valid (n : Nat) :
    (blockSize n).isSome = true ↔ 8 ≤ n ∧ n ≤ 65464 := by
  change (blockSize n).isSome = true ↔ minBlockBytes ≤ n ∧ n ≤ maxBlockBytes
  unfold blockSize
  split <;> simp_all

theorem seconds_valid (n : Nat) :
    (seconds n).isSome = true ↔ 1 ≤ n ∧ n ≤ 255 := by
  change (seconds n).isSome = true ↔ minTimeoutSeconds ≤ n ∧ n ≤ maxTimeoutSeconds
  unfold seconds
  split <;> simp_all

/-- Option values are decimal strings, without signs, spaces or separators. -/
private def number (s : String) : Except Fault Nat := do
  unless s.toList.all Char.isDigit do throw .negotiation
  let some n := s.toNat? | throw .negotiation
  return n

/-- RFC 2349 uses zero in a read request to ask for the download size. -/
private def downloadSizeQuery : Nat := 0

/-- RFC 7440 permits any positive 16-bit block count in the request. -/
private def validWindowSize (blocks : Nat) : Bool :=
  0 < blocks && blocks < UInt16.size

private def stopAndWaitBlocks : Nat := 1

/-- RFC 2348 permits reducing a block size. RFC 2349 requires the same
timeout and upload size. Only stop-and-wait windows are supported. -/
def accepts (dir : Direction) (key : String) (asked actual : Nat) : Bool :=
  match key with
  | "blksize" => (blockSize asked).isSome && (blockSize actual).isSome && actual ≤ asked
  | "timeout" => (seconds actual).isSome && actual == asked
  | "tsize" => if dir = .read then asked == downloadSizeQuery else actual == asked
  | "windowsize" => validWindowSize asked && actual == stopAndWaitBlocks
  | _ => false

theorem accepted_block (dir : Direction) (asked n : Nat)
    (h : accepts dir "blksize" asked n = true) :
    8 ≤ n ∧ n ≤ asked ∧ asked ≤ 65464 := by
  simp [accepts, blockSize_valid] at h
  omega

theorem accepted_timeout (dir : Direction) (asked n : Nat) :
    accepts dir "timeout" asked n = true ↔ (1 ≤ n ∧ n ≤ 255) ∧ n = asked := by
  simp [accepts, seconds_valid]

theorem upload_size_exact (asked n : Nat) :
    accepts .write "tsize" asked n = true ↔ n = asked := by
  simp [accepts]

theorem download_size_query (asked n : Nat) :
    accepts .read "tsize" asked n = true ↔ asked = 0 := by
  simp [accepts, downloadSizeQuery]

/-- Start from defaults. An option absent from the OACK has no effect. -/
def negotiate (r : Request) (reply : Fields) : Except Fault Settings := do
  if reply.isEmpty then throw .negotiation
  let mut config : Settings := {}
  for (key, value) in reply do
    let some (_, wanted) := r.options.find? (·.1 == key) | throw .negotiation
    let n ← number value
    unless accepts r.direction key (← number wanted) n do throw .negotiation
    match key with
    | "blksize" =>
      let some block := blockSize n | throw .negotiation
      config := { config with block }
    | "timeout" => config := { config with timeout := seconds n }
    | "tsize" => config := { config with size := some n }
    | _ => pure ()
  return config

/-- Unknown extensions are omitted. Empty replies use unextended RFC 1350.
The server knows the download size only when it can determine it up front. -/
def offer (r : Request) (readSize : Option Nat) : Except Fault (Fields × Settings) := do
  let mut chosen : Fields := []
  for (key, value) in r.options do
    let actual := match key with
      | "timeout" | "blksize" => some value
      | "windowsize" => some (toString stopAndWaitBlocks)
      | "tsize" => if r.direction == .write then some value else readSize.map toString
      | _ => none
    let some actual := actual | continue
    chosen := (key, actual) :: chosen
  if chosen.isEmpty then return ([], {})
  let reply := chosen.reverse
  return (reply, ← negotiate r reply)

#guard
  let window := accepts .read "windowsize"
  !window 0 1 && window 1 1 && window 65535 1 && !window 65536 1 && !window 8 2
#guard
  let req : Request := ⟨.read, "x", .octet, [("blksize", "1024"), ("timeout", "2")]⟩
  (negotiate req [("blksize", "8")]).toOption.map (·.block.val) == some 8 &&
  (negotiate req [("timeout", "2")]).toOption.map (·.block.val) == some 512 &&
  (negotiate req [("blksize", "1025")]).toOption.isNone &&
  (negotiate req [("timeout", "1")]).toOption.isNone &&
  (negotiate req [("tsize", "0")]).toOption.isNone &&
  (negotiate req []).toOption.isNone
#guard
  let req : Request := ⟨.read, "x", .octet, [("tsize", "0"), ("vendor", "x"), ("windowsize", "8")]⟩
  (offer req (some 1042)).toOption.map Prod.fst == some [("tsize", "1042"), ("windowsize", "1")]

end Lutils.Tftp
