/- setfacl utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runSetfacl : Applet := command "setfacl --set=ACL FILE..." fun args => do
  match args with
  | "--set" :: spec :: paths => replaceAcl spec paths
  | flag :: paths =>
      unless flag.startsWith "--set=" do invalid "expected --set=ACL"
      replaceAcl (flag.drop 6).toString paths
  | _ => invalid "missing ACL"

/-- Multicall registration for `setfacl`. -/
abbrev SetfaclApplet := AppletTag "setfacl" runSetfacl

end Lutils
