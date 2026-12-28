-- SPDX-License-Identifier: Apache-2.0
/- Unix mode tags shared by archive readers and file metadata. -/
namespace Lutils

def FileStat.typeMask : Nat := 0o170000

-- File type codes in the st_mode field, masked by S_IFMT.
@[match_pattern] def FileStat.fifoType : Nat := 0o010000
@[match_pattern] def FileStat.charDeviceType : Nat := 0o020000
@[match_pattern] def FileStat.directoryType : Nat := 0o040000
@[match_pattern] def FileStat.blockDeviceType : Nat := 0o060000
@[match_pattern] def FileStat.regularType : Nat := 0o100000
@[match_pattern] def FileStat.symlinkType : Nat := 0o120000
@[match_pattern] def FileStat.socketType : Nat := 0o140000

def FileStat.typeBits (mode : Nat) : Nat := mode &&& FileStat.typeMask

end Lutils
