-- SPDX-License-Identifier: Apache-2.0
import Lutils.Ls.Main

namespace Lutils

/-- Format directory entries in columns even when stdout is a pipe. -/
def runDir : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "dir [OPTION]... [FILE]..." args then return code
  match ← parseLs prog args with
  | .error code => return code
  | .ok opts =>
      let path : System.FilePath := opts.files.headD "."
      if opts.files.length <= 1 && !opts.directory && !opts.onePerLine then
        if ← path.isDir then
          let width := ((← IO.getEnv "COLUMNS").bind String.toNat?).getD 80
          return ← listDir prog opts true width path opts.recursive
      runLs prog args

/-- Standalone entry point for `dir`. -/
abbrev DirApplet := AppletTag "dir" runDir

end Lutils
