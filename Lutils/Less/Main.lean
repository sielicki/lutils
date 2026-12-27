-- SPDX-License-Identifier: Apache-2.0
import Lutils.Cat.Main

namespace Lutils

/-- Redirected output uses cat's checked, bounded byte stream. -/
def runLess : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "less [OPTIONS] [FILE]... (redirected output)" args then
    return code
  if ← (← IO.getStdout).isTty then
    reportError prog "interactive paging is unsupported"
    return exitFail
  let (before, after) := splitDoubleDash args
  let mut files := #[]
  for arg in before do
    if arg == "-" || !arg.startsWith "-" then
      files := files.push arg
    else if !((arg.toList.drop 1).all (fun c => "EMmN~IFSRsX".contains c)) then
      reportError prog s!"unsupported option '{arg}'"
      return exitFail
  runCat prog ("--" :: (files.toList ++ after))

abbrev LessApplet := AppletTag "less" runLess

end Lutils
