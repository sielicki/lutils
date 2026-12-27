-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Lutils.Swapon.Report

namespace Lutils

def runSwapon : Applet :=
  TextApplet.run "swapon [-s | --show[=COLUMNS] [--raw] [--bytes] [--noheadings]] [--sysroot DIR]"
    fun args => do
      let query ← IO.ofExcept (Swapon.parseQuery args)
      let input ← IO.FS.readFile (query.root / "proc/swaps")
      for line in Swapon.report query input do
        IO.println (← IO.ofExcept line)
      return exitOk

abbrev SwaponApplet := AppletTag "swapon" runSwapon

end Lutils
