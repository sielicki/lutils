-- SPDX-License-Identifier: Apache-2.0
import Lutils.Ls.Main

namespace Lutils

/-- Format directory entries in columns even when stdout is a pipe. -/
def runDir : Applet := fun prog args =>
  withLsOptions prog "dir [OPTION]... [FILE]..." args fun opts => do
    let path : System.FilePath := opts.files.headD "."
    if opts.files.length <= 1 && !opts.directory && !opts.onePerLine then
      if ← path.isDir then
        let width := ((← IO.getEnv "COLUMNS").bind String.toNat?).getD 80
        return ← listDir prog opts true width path opts.recursive
    listLsPaths prog opts

/-- Standalone entry point for `dir`. -/
abbrev DirApplet := AppletTag "dir" runDir

end Lutils
