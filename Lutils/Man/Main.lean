-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet

namespace Lutils
namespace Man

def defaultSections := ["0p", "1", "1p", "2", "3", "3p", "4", "5", "6", "7", "8", "9"]

structure Query where
  path : Option String
  showAll : Bool
  sections : List String
  pages : List String
  deriving DecidableEq

private def plan (path : Option String) (showAll : Bool) (first : String) (rest : List String) :
    Query :=
  if first ∈ defaultSections ∧ rest ≠ [] then
    ⟨path, showAll, [first], rest⟩
  else
    ⟨path, showAll, defaultSections, first :: rest⟩

open scoped TextApplet in
def parse (args : List String) : Except String Query := do
  let opts ← cli% args ["-w", "-a", "-aw", "-wa", "-M" : required]
  let combined := opts.has "-aw" || opts.has "-wa"
  unless opts.has "-w" || combined do throw "only page lookup (-w) is supported"
  let first :: rest := opts.operands | throw "missing manual page"
  return plan (opts.options.lookup "-M") (combined || opts.has "-a") first rest

/-- After -w --, no page can override the path or enable -a. Only a recognized
section with at least one following page is taken out of the page list. -/
theorem parse_after_terminator (first : String) (rest : List String) :
    parse ("-w" :: "--" :: first :: rest) =
      if first ∈ defaultSections ∧ rest ≠ [] then .ok ⟨none, false, [first], rest⟩
      else .ok ⟨none, false, defaultSections, first :: rest⟩ := by
  unfold parse
  rw [TextApplet.parseArgs_cons_flag, TextApplet.parseArgs_after_terminator]
  · change (Except.ok (plan none false first rest) : Except String Query) = _
    unfold plan
    split <;> rfl
  · decide
  · decide

def roots (path : String) : List String :=
  let defaults := ["/usr/local/share/man", "/usr/local/man", "/usr/share/man", "/usr/man"]
  ((path.splitOn ":").flatMap fun dir => if dir.isEmpty then defaults else [dir]).eraseDups

inductive Target where
  | direct (stem : String)
  | named (name : String) (sections : List String)
  deriving DecidableEq

def target (page : String) (sections : List String) : Target :=
  if page.contains '/' then .direct page
  else
    let suffix := (page.splitOn ".").getLast?.getD ""
    if defaultSections.contains suffix && page != suffix then
      .named (page.dropEnd (suffix.length + 1)).copy [suffix]
    else .named page sections

#guard parse ["-wa", "-Mone", "-M", "two", "5", "demo"] = .ok ⟨some "two", true, ["5"], ["demo"]⟩
#guard parse ["-w", "--", "-M", "-a"] = .ok ⟨none, false, defaultSections, ["-M", "-a"]⟩
#guard parse ["-w", "1"] = .ok ⟨none, false, defaultSections, ["1"]⟩
#guard parse ["demo"] = .error "only page lookup (-w) is supported"
#guard parse ["-w"] = .error "missing manual page"
#guard parse ["-w", "-M"] = .error "missing value for -M"
#guard roots "one::two:one" ==
  ["one", "/usr/local/share/man", "/usr/local/man", "/usr/share/man", "/usr/man", "two"]
#guard target "./demo.5" ["1"] = .direct "./demo.5"
#guard target "a.b.3p" ["1"] = .named "a.b" ["3p"]
#guard target "a.b" ["1"] = .named "a.b" ["1"]

end Man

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

private def manLookup (target : Man.Target) (roots : List String) (showAll : Bool) : IO Bool := do
  match target with
  | .direct stem => locatePage stem
  | .named name sections =>
    let mut found := false
    for root in roots do
      for sect in sections do
        -- Prefer a formatted page to its source in the same section.
        for kind in ["cat", "man"] do
          let stem := System.FilePath.mk root / (kind ++ sect) / (name ++ "." ++ sect)
          if ← locatePage stem.toString then
            if !showAll then return true
            found := true
            break
    return found

def runMan : Applet := TextApplet.run "man -w [-a] [-M PATH] [SECTION] PAGE..." fun args => do
  let query ← IO.ofExcept (Man.parse args)
  let path ← match query.path with
    | some path => pure path
    | none => do pure ((← IO.getEnv "MANPATH").getD "")
  let roots := Man.roots path
  let mut code := exitOk
  for page in query.pages do
    unless ← manLookup (Man.target page query.sections) roots query.showAll do
      reportError "man" s!"no manual entry for '{page}'"
      code := exitFail
  return code

abbrev ManApplet := AppletTag "man" runMan

end Lutils
