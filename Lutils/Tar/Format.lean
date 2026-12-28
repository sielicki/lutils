-- SPDX-License-Identifier: Apache-2.0

namespace Lutils.Tar

/-- Headers occupy one block and member data starts on a block boundary. -/
def blockSize : Nat := 512

/-- A byte range in a USTAR header. -/
structure HeaderField where
  offset : Nat
  width : Nat

def HeaderField.stop (field : HeaderField) : Nat := field.offset + field.width

-- Mode, user and group IDs, and device numbers use the shorter octal fields.
def shortOctalWidth : Nat := 8
def HeaderField.name : HeaderField := ⟨0, 100⟩
def HeaderField.mode : HeaderField := ⟨100, shortOctalWidth⟩
def HeaderField.size : HeaderField := ⟨124, 12⟩
def HeaderField.mtime : HeaderField := ⟨136, 12⟩
def HeaderField.checksum : HeaderField := ⟨148, 8⟩
def typeFlagOffset : Nat := 156
def HeaderField.linkName : HeaderField := ⟨157, 100⟩
def HeaderField.magic : HeaderField := ⟨257, 6⟩
def HeaderField.namePrefix : HeaderField := ⟨345, 155⟩

-- A NUL type flag denotes a regular file in older archives.
def Tag.legacyFile : UInt8 := 0
def Tag.file : UInt8 := '0'.toNat.toUInt8
def Tag.hardLink : UInt8 := '1'.toNat.toUInt8
def Tag.symlink : UInt8 := '2'.toNat.toUInt8
def Tag.directory : UInt8 := '5'.toNat.toUInt8
def Tag.pax : UInt8 := 'x'.toNat.toUInt8
def Tag.globalPax : UInt8 := 'g'.toNat.toUInt8
def Tag.gnuLongName : UInt8 := 'L'.toNat.toUInt8
def Tag.gnuLongLink : UInt8 := 'K'.toNat.toUInt8

end Lutils.Tar
