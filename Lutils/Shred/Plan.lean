-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.RoundUp

namespace Lutils.Shred

def usage := "shred [-n N | --iterations=N] [-x | --exact] [-z | --zero] FILE"

structure Options where
  count : Nat := 3
  exactSize : Bool := false
  zero : Bool := false
  deriving BEq

structure Request where
  options : Options
  file : String
  operand : file.startsWith "-" = false

private def iterations (raw : String) : Except String Nat :=
  match raw.toNat? with
  | some n => .ok n
  | none => .error "invalid iteration count"

/-- Only the final argument may be a file. Parse everything before opening it. -/
def parse (args : List String) : Except String Request := go {} args
where
  go (opts : Options) : List String → Except String Request
    | [] => .error "missing file"
    | [file] =>
      if h : file.startsWith "-" = false then .ok ⟨opts, file, h⟩
      else .error "expected a file operand"
    | "-n" :: raw :: rest | "--iterations" :: raw :: rest => do
      let count ← iterations raw
      go { opts with count } rest
    | "-x" :: rest | "--exact" :: rest => go { opts with exactSize := true } rest
    | "-z" :: rest | "--zero" :: rest => go { opts with zero := true } rest
    | option :: rest => do
      unless option.startsWith "--iterations=" do throw s!"expected {usage}"
      let count ← iterations (option.drop "--iterations=".length).copy
      go { opts with count } rest

def maxOffset : Nat := 2 ^ 63 - 1

/-- Fall back to 512 bytes when the filesystem reports no usable block size. -/
def blockSize (reported : Int) : Nat := if 0 < reported then reported.toNat else 512

theorem blockSize_pos (reported : Int) : 0 < blockSize reported := by
  unfold blockSize
  split <;> omega

def overwriteSizes (size block : Nat) (exactSize : Bool) : List Nat :=
  if exactSize || size == 0 then [size]
  else
    let target := min (ceilDiv size block * block) maxOffset
    -- GNU overwrites small files at their original size before extending them.
    if size < block then [size, target] else [target]

/-- Each planned pass covers the file, adds less than a block and fits
the native signed offset even when rounding would exceed that limit. -/
theorem overwriteSizes_bounds (size block target : Nat) (exactSize : Bool)
    (fits : size ≤ maxOffset) (positive : 0 < block)
    (planned : target ∈ overwriteSizes size block exactSize) :
    size ≤ target ∧ target < size + block ∧ target ≤ maxOffset := by
  obtain ⟨lo, hi⟩ := ceilDiv_bounds size positive
  simp only [overwriteSizes] at planned
  split at planned
  · simp at planned
    omega
  · split at planned <;> simp at planned <;> omega

/-- Only the bytes already written in this pass can extend the expected length. -/
def expectedSize (initial position : Nat) : Nat := max initial position

/-- A short write grows the file only by the portion past its original end. -/
theorem expectedSize_growth (initial position written : Nat) :
    expectedSize initial (position + written) =
      expectedSize initial position + (written - (initial - position)) := by
  unfold expectedSize
  omega

def chunkSize (size offset : Nat) : Nat := min 65536 (size - offset)

/-- Every write advances the offset and stays inside this pass. -/
theorem chunk_bounds (size offset : Nat) (more : offset < size) :
    offset < offset + chunkSize size offset ∧ offset + chunkSize size offset ≤ size ∧
      chunkSize size offset ≤ 65536 := by
  unfold chunkSize
  omega

#guard ((parse ["--iterations=0", "-z", "--exact", "f"]).toOption.map Request.options) ==
  some ⟨0, true, true⟩
#guard (parse ["-n", "1"]).toOption.isNone
#guard (parse ["--iterations=-1", "-z", "file"]).toOption.isNone
#guard (parse ["-x", "-z"]).toOption.isNone
#guard (parse ["first", "second"]).toOption.isNone
#guard blockSize (-1) == 512
#guard blockSize 0 == 512
#guard blockSize 4096 == 4096
#guard expectedSize 65537 17 == 65537
#guard expectedSize 4 17 == 17
#guard overwriteSizes 0 4096 false == [0]
#guard overwriteSizes 3 4096 false == [3, 4096]
#guard overwriteSizes 4096 4096 false == [4096]
#guard overwriteSizes 4097 4096 true == [4097]
#guard overwriteSizes 4097 4096 false == [8192]
#guard overwriteSizes maxOffset 4096 false == [maxOffset]
#guard chunkSize 65537 65536 == 1

end Lutils.Shred
