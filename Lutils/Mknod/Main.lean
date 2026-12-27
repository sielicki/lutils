-- SPDX-License-Identifier: Apache-2.0
/- mknod utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runMknod : Applet := command "mknod NAME p" fun args => do
  let [path, "p"] := args | invalid "only FIFO nodes (NAME p) are supported"
  makeFifo path

/-- Standalone entry point for `mknod`. -/
abbrev MknodApplet := AppletTag "mknod" runMknod

end Lutils
