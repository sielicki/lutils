-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- Usage: `uname [-asnrvmo]`. Select the operating system with `-o` or `--operating-system`. -/
def runUname : Applet := linuxApplet "uname [-asnrvmo]" fun args => do
  let mut flags := ""
  for arg in args do
    match arg with
    | "--all" => flags := flags.push 'a'
    | "--kernel-name" => flags := flags.push 's'
    | "--nodename" => flags := flags.push 'n'
    | "--kernel-release" => flags := flags.push 'r'
    | "--kernel-version" => flags := flags.push 'v'
    | "--machine" => flags := flags.push 'm'
    | "--operating-system" => flags := flags.push 'o'
    | _ =>
        unless arg.startsWith "-" && arg.length > 1 do usageError
        for c in arg.toList.tail do
          unless "asnrvmo".contains c do usageError
          flags := flags.push c
  let all := flags.contains 'a'
  let mut fields := #[]
  if all || flags.isEmpty || flags.contains 's' then fields := fields.push (← kernelValue "ostype")
  if all || flags.contains 'n' then fields := fields.push (← kernelValue "hostname")
  if all || flags.contains 'r' then fields := fields.push (← kernelValue "osrelease")
  if all || flags.contains 'v' then fields := fields.push (← kernelValue "version")
  if all || flags.contains 'm' then fields := fields.push architecture
  if all || flags.contains 'o' then fields := fields.push "GNU/Linux"
  IO.println (" ".intercalate fields.toList)
  return exitOk

abbrev UnameApplet := AppletTag "uname" runUname

end Lutils
