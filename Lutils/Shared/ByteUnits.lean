-- SPDX-License-Identifier: Apache-2.0

namespace Lutils.ByteUnits

-- Each command chooses which suffixes to accept and how to round.
abbrev binaryStep : Nat := 1024
abbrev decimalStep : Nat := 1000

abbrev bytesPerKiB : Nat := binaryStep
abbrev bytesPerMiB : Nat := bytesPerKiB * binaryStep
abbrev bytesPerGiB : Nat := bytesPerMiB * binaryStep

abbrev bytesPerKB : Nat := decimalStep
abbrev bytesPerMB : Nat := bytesPerKB * decimalStep
abbrev bytesPerGB : Nat := bytesPerMB * decimalStep

/-- Exclusive upper bound on a nonnegative signed 64-bit file offset. -/
abbrev fileOffsetLimit : Nat := 2 ^ 63

end Lutils.ByteUnits
