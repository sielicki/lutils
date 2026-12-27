-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet

namespace Lutils

namespace Which

open scoped TextApplet in
def parse (args : List String) : Except String (Bool × List String) := do
  let opts ← cli% args ["-a"]
  if opts.operands.isEmpty then throw "missing command name"
  return (opts.has "-a", opts.operands)

def searchPath (path : Option String) : List String :=
  (path.getD "/sbin:/usr/sbin:/bin:/usr/bin").splitOn ":"

/-- A slash bypasses PATH. An empty directory leaves the operand unchanged. -/
def directories (name : String) (path : List String) : List String :=
  if name.contains '/' then [""] else path

def candidate (name dir : String) : String :=
  if dir = "" then name else dir ++ "/" ++ name

/-- The current directory is tried at its exact position in PATH. An explicit
path is tried just once, regardless of the surrounding entries. -/
theorem empty_entry (name : String) (before after : List String) :
    (directories name (before ++ "" :: after)).map (candidate name) =
      if name.contains '/' then [name]
      else before.map (candidate name) ++ name :: after.map (candidate name) := by
  cases h : name.contains '/' <;> simp [directories, candidate, h]

#guard (parse ["-a", "tool", "--", "-a"]).toOption == some (true, ["tool", "-a"])
#guard (parse ["-a"]).toOption.isNone
#guard searchPath none == ["/sbin", "/usr/sbin", "/bin", "/usr/bin"]
#guard searchPath (some "") == [""]
#guard (directories "tool" (searchPath (some "bin::bin:"))).map (candidate "tool") ==
  ["bin/tool", "tool", "bin/tool", "tool"]
#guard (directories "./tool" ["bin", "", "sbin"]).map (candidate "./tool") == ["./tool"]

end Which

@[extern "lu_find_access"] private opaque whichAccess (path : @& String) (mode : UInt8) : IO Bool

private def executableFile (name : String) : IO Bool := do
  unless ← whichAccess name 1 do return false
  let .ok info ← (System.FilePath.mk name).metadata.toBaseIO | return false
  return info.type == .file

def runWhich : Applet := TextApplet.run "which [-a] NAME..." fun args => do
  let (all, names) ← IO.ofExcept (Which.parse args)
  let path := Which.searchPath (← IO.getEnv "PATH")
  let mut code := exitOk
  for name in names do
    let mut found := false
    for dir in Which.directories name path do
      let candidate := Which.candidate name dir
      if ← executableFile candidate then
        IO.println candidate
        found := true
        if !all then break
    if !found then code := exitFail
  return code

abbrev WhichApplet := AppletTag "which" runWhich

end Lutils
