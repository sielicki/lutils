-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.RoundNearest

namespace Lutils.MemorySize

private def selectUnit (bytes scale : Nat) (suffix : String) : List String → Nat × String
  | [] => (scale, suffix)
  | unit :: rest =>
    let next := scale * ByteUnits.binaryStep
    if bytes < next then (scale, suffix) else selectUnit bytes next unit rest

/-- Compact util-linux sizes. Choose the unit before rounding to tenths. -/
def render (bytes : Nat) : String :=
  let (scale, suffix) := selectUnit bytes 1 "B" ["K", "M", "G", "T", "P", "E"]
  let tenths := roundNearest (10 * bytes) scale
  let whole := tenths / 10
  let fraction := tenths % 10
  if fraction == 0 then s!"{whole}{suffix}" else s!"{whole}.{fraction}{suffix}"

#guard [0, 1023, 1024, 1536, 1048575, 1048576].map render ==
  ["0B", "1023B", "1K", "1.5K", "1024K", "1M"]
#guard render 1280 == "1.3K"
#guard render (2 ^ 60) == "1E" && render (2 ^ 70) == "1024E"

end Lutils.MemorySize
