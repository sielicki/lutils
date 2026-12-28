-- SPDX-License-Identifier: Apache-2.0
/- Bzip2 wire format, MSB first. Blocks need not start on a byte boundary.
   https://github.com/dsnet/compress/blob/master/doc/bzip2-format.pdf -/

namespace Lutils.Compression.Bzip2Format

def markerBits : Nat := 48
def blockMarker : Nat := 0x314159265359
def endMarker : Nat := 0x177245385090
def crcBits : Nat := 32
def blockCRCSeed : UInt32 := 0xffffffff
def originBits : Nat := 24

-- A count byte follows this many identical bytes before the BWT.
def runPrefixLength : Nat := 4

-- One presence bit per group, then one bit per byte in each present group.
def alphabetGroupSize : Nat := 16
def alphabetGroupCount : Nat := UInt8.size / alphabetGroupSize

def tableCountBits : Nat := 3
def minTables : Nat := 2
def maxTables : Nat := 6
def selectorCountBits : Nat := 15
def symbolsPerSelector : Nat := 50
def initialLengthBits : Nat := 5
def maxCodeLength : Nat := 20

-- RUNA and RUNB replace rank zero. The end-of-block symbol follows the other ranks.
def runSymbolCount : Nat := 2
def symbolCount (alphabetSize : Nat) : Nat := alphabetSize + runSymbolCount
def endOfBlock (alphabetSize : Nat) : Nat := symbolCount alphabetSize - 1

end Lutils.Compression.Bzip2Format
