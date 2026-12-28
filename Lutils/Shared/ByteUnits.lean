-- SPDX-License-Identifier: Apache-2.0

namespace Lutils.ByteUnits

-- Each command chooses which suffixes to accept and how to round.
/-- The traditional `b` count suffix and the default `dd` record size. -/
abbrev blockBytes : Nat := 512

abbrev binaryStep : Nat := 1024
abbrev decimalStep : Nat := 1000

abbrev bytesPerKiB : Nat := binaryStep
abbrev bytesPerMiB : Nat := bytesPerKiB * binaryStep
abbrev bytesPerGiB : Nat := bytesPerMiB * binaryStep
abbrev bytesPerTiB : Nat := bytesPerGiB * binaryStep

abbrev bytesPerKB : Nat := decimalStep
abbrev bytesPerMB : Nat := bytesPerKB * decimalStep
abbrev bytesPerGB : Nat := bytesPerMB * decimalStep
abbrev bytesPerTB : Nat := bytesPerGB * decimalStep

/-- Exclusive upper bound on a nonnegative signed 64-bit file offset. -/
abbrev fileOffsetLimit : Nat := 2 ^ 63

end Lutils.ByteUnits
