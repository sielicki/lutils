/- tsort utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

def runTsort : Applet := TextApplet.run "tsort [FILE]" fun args => do
  let opts ← TextApplet.parse args [] []
  if opts.operands.length > 1 then throw (IO.userError "extra operand")
  let mut words := wordsOf (← TextApplet.readText opts.operands)
  let mut nodes : List String := []
  let mut edges : List (String × String) := []
  while !words.isEmpty do
    let a :: b :: more := words | throw (IO.userError "odd number of tokens")
    words := more
    if !nodes.contains a then nodes := a :: nodes
    if !nodes.contains b then nodes := b :: nodes
    if a != b then edges := (a, b) :: edges
  nodes := nodes.reverse
  while !nodes.isEmpty do
    let some next := nodes.find? (fun node => !edges.any (fun edge => edge.2 == node))
      | throw (IO.userError "input contains a loop")
    putStr (next ++ "\n")
    nodes := nodes.erase next
    edges := edges.filter (fun edge => edge.1 != next)
  return exitOk

/-- Multicall registration for `tsort`. -/
abbrev TsortApplet := AppletTag "tsort" runTsort

end Lutils
