-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils.Linux

/-- Linux escapes whitespace and backslashes in mount tables. Decode backslashes last. -/
def mountName (s : String) : String :=
  (((s.replace "\\040" " ").replace "\\011" "\t").replace "\\012" "\n").replace "\\134" "\\"

end Lutils.Linux
