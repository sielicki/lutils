import Lutils.Realpath.Main

namespace Lutils


/-- Canonicalization modes use the same path traversal as realpath. -/
def runReadlink : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "readlink -f|-e|-m FILE..." args then return code
  let (before, _) := splitDoubleDash args
  let mut forwarded := []
  let mut canonical := false
  for opt in before do
    if opt == "-f" || opt == "--canonicalize" then
      canonical := true
    else
      if ["-e", "-m", "--canonicalize-existing", "--canonicalize-missing"].contains opt then
        canonical := true
      if opt.startsWith "-" && !["-e", "-m", "-z", "--zero",
          "--canonicalize-existing", "--canonicalize-missing"].contains opt then
        reportError prog s!"unsupported option '{opt}'"
        return exitFail
      forwarded := opt :: forwarded
  if !canonical then
    reportError prog "only canonicalization modes (-f, -e, -m) are supported"
    return exitFail
  runRealpath prog (forwarded.reverse ++ args.drop before.length)

/-- Multicall registration for `readlink`. -/
abbrev ReadlinkApplet := AppletTag "readlink" runReadlink

end Lutils
