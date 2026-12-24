/- chacl utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runChacl : Applet := command "chacl -l FILE... | chacl ACL FILE..." fun args => do
  let spec :: paths := args | invalid "expected -l or an access ACL"
  if spec == "-l" then
    forPaths paths fun path => do
      let lines := (← accessAcl path "").splitOn "\n"
      let body := ",".intercalate (lines.filter (!·.isEmpty))
      IO.println s!"{path} [{body}]"
  else
    replaceAcl spec paths

/-- Multicall registration for `chacl`. -/
abbrev ChaclApplet := AppletTag "chacl" runChacl

end Lutils
