-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Mode

/-- All permission and special bits, excluding the file type. -/
def permissionMask : Nat := 0o7777

-- The special bits occupy the octal digit above the three rwx classes.
def setuidMask : Nat := 0o4000
def setgidMask : Nat := 0o2000
def stickyMask : Nat := 0o1000
def setIdMask : Nat := setuidMask ||| setgidMask

-- Bit positions within one rwx class.
def readBit : Nat := 2
def writeBit : Nat := 1
def executeBit : Nat := 0

def classMask : Nat := 0o7
def groupShift : Nat := 3
def userShift : Nat := 6

/-- Execute permission for owner, group and other. -/
def executeMask : Nat := 0o111

end Lutils.Mode
