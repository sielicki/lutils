-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.UuFormat

def classicHeader := "begin"
def base64Header := "begin-base64"
def classicEnd := "end"
def base64End := "===="

/-- Both encoders wrap after 45 input bytes. Only classic lines declare this count. -/
def maxLineBytes : Nat := 45

-- Classic digits start at space. The encoder emits a backtick for zero,
-- and the decoder accepts either spelling.
def digitRadix : Nat := 64
def digitOffset : Nat := ' '.toNat
def zeroDigit : Char := '`'

-- Accept special mode bits in a header, but store and restore only rwx bits.
def maxHeaderMode : Nat := 0o7777
def permissionMask : Nat := 0o777

end Lutils.UuFormat
