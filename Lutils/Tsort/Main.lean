-- SPDX-License-Identifier: Apache-2.0
/- Usage: tsort [FILE] reads whitespace-separated pairs from FILE or standard input (-). -/
import Lutils.Shared.TextApplet
import Std.Data.HashMap

namespace Lutils

def runTsort : Applet := TextApplet.run "tsort [FILE]" fun args => do
  let opts ← TextApplet.parse args [] []
  if opts.operands.length > 1 then throw (IO.userError "extra operand")
  let mut words := wordsOf (← TextApplet.readText opts.operands)
  let mut indegree : Std.HashMap String Nat := {}
  let mut successors : Std.HashMap String (List String) := {}
  while !words.isEmpty do
    let a :: b :: more := words | throw (IO.userError "odd number of tokens")
    words := more
    if !indegree.contains a then indegree := indegree.insert a 0
    if a != b then
      indegree := indegree.insert b (indegree.getD b 0 + 1)
      successors := successors.insert a (b :: successors.getD a [])
  -- GNU tsort sorts the initial roots, then queues successors in reverse input order.
  let mut ready : Array String := #[]
  for (node, count) in indegree do
    if count == 0 then ready := ready.push node
  ready := ready.qsort (· < ·)
  let mut i := 0
  while h : i < ready.size do
    let next := ready[i]
    putStr (next ++ "\n")
    i := i + 1
    for node in successors.getD next [] do
      let remaining := indegree.getD node 0 - 1
      indegree := indegree.insert node remaining
      if remaining == 0 then ready := ready.push node
  if i < indegree.size then throw (IO.userError "input contains a loop")
  return exitOk

/-- Standalone entry point for `tsort`. -/
abbrev TsortApplet := AppletTag "tsort" runTsort

end Lutils
