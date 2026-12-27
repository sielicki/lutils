-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private def manSections := ["0p", "1", "1p", "2", "3", "3p", "4", "5", "6", "7", "8", "9"]

private def locatePage (stem : String) : IO Bool := do
  for ext in [".lzma", ".xz", ".bz2", ".gz", "", ".zst"] do
    let path := System.FilePath.mk (stem ++ ext)
    try
      if (← path.metadata).type != .file then continue
      discard <| IO.FS.Handle.mk path .read
    catch _ => continue
    IO.println path.toString
    return true
  return false

private def manLookup (page : String) (roots sections : List String) (showAll : Bool) : IO Bool := do
  if page.contains '/' then return ← locatePage page
  let suffix := (page.splitOn ".").getLast?.getD ""
  let (name, order) := if manSections.contains suffix && page != suffix then
      ((page.dropEnd (suffix.length + 1)).copy, [suffix])
    else (page, sections)
  let mut found := false
  for root in roots do
    for section in order do
      -- Prefer a formatted page to its source in the same section.
      for kind in ["cat", "man"] do
        let stem := System.FilePath.mk root / (kind ++ section) / (name ++ "." ++ section)
        if ← locatePage stem.toString then
          if !showAll then return true
          found := true
          break
  return found

def runMan : Applet := TextApplet.run "man -w [-a] [-M PATH] [SECTION] PAGE..." fun args => do
  let opts ← TextApplet.parse args ["-w", "-a", "-aw", "-wa"] ["-M"]
  let combined := opts.has "-aw" || opts.has "-wa"
  unless opts.has "-w" || combined do throw (IO.userError "only page lookup (-w) is supported")
  let first :: rest := opts.operands | throw (IO.userError "missing manual page")
  let (sections, pages) := if manSections.contains first && !rest.isEmpty then
      ([first], rest) else (manSections, opts.operands)
  let defaults := ["/usr/local/share/man", "/usr/local/man", "/usr/share/man", "/usr/man"]
  let path := opts.get "-M" ((← IO.getEnv "MANPATH").getD "")
  let roots := ((path.splitOn ":").flatMap fun dir => if dir.isEmpty then defaults else [dir]).eraseDups
  let mut code := exitOk
  for page in pages do
    unless ← manLookup page roots sections (combined || opts.has "-a") do
      reportError "man" s!"no manual entry for '{page}'"
      code := exitFail
  return code

abbrev ManApplet := AppletTag "man" runMan

end Lutils
