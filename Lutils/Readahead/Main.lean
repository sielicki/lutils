-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

@[extern "lu_readahead"] private opaque prefetchFile (path : @& String) : IO Unit

/-- Ask the kernel to prefetch each file without copying its contents into Lean. -/
def runReadahead : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "readahead FILE..." args then return code
  if args.isEmpty then
    reportError prog "missing file operand"
    return exitFail
  let mut code := exitOk
  for path in args do
    try prefetchFile path
    catch e =>
      reportError prog s!"can't open '{path}': {describeError e}"
      code := exitFail
  return code

abbrev ReadaheadApplet := AppletTag "readahead" runReadahead

end Lutils
