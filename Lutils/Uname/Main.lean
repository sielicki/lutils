-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

namespace Uname

inductive Field where
  | kernelName | nodename | release | kernelVersion | machine | operatingSystem
  deriving DecidableEq

def fieldOrder : List Field :=
  [.kernelName, .nodename, .release, .kernelVersion, .machine, .operatingSystem]

def selectFields (requested : List Field) : List Field :=
  fieldOrder.filter requested.contains

theorem selectFields_sublist (requested : List Field) :
    (selectFields requested).Sublist fieldOrder :=
  List.filter_sublist

/-- Each requested field appears exactly once, regardless of repetitions or argument order. -/
theorem count_selectFields (requested : List Field) (field : Field) :
    (selectFields requested).count field = if field ∈ requested then 1 else 0 := by
  have covered : field ∈ fieldOrder := by cases field <;> decide
  have unique := (selectFields_sublist requested).nodup (by decide)
  rw [unique.count]
  simp [selectFields, covered]

private def flagsOf : String → Option (List Char)
  | "--all" => some ['a']
  | "--kernel-name" => some ['s']
  | "--nodename" => some ['n']
  | "--kernel-release" => some ['r']
  | "--kernel-version" => some ['v']
  | "--machine" => some ['m']
  | "--operating-system" => some ['o']
  | arg => do
      let '-' :: c :: cs := arg.toList | none
      return c :: cs

def parseFields (args : List String) : Option (List Field) := do
  let mut fields : List Field := []
  for arg in args do
    let flags ← flagsOf arg
    for flag in flags do
      match flag with
      | 'a' => fields := fieldOrder
      | 's' => fields := .kernelName :: fields
      | 'n' => fields := .nodename :: fields
      | 'r' => fields := .release :: fields
      | 'v' => fields := .kernelVersion :: fields
      | 'm' => fields := .machine :: fields
      | 'o' => fields := .operatingSystem :: fields
      | _ => none
  return selectFields (if args.isEmpty then [.kernelName] else fields)

#guard parseFields [] == some [.kernelName]
#guard parseFields ["-m", "--kernel-release", "-s"] == some [.kernelName, .release, .machine]
#guard parseFields ["-nr", "-n", "--kernel-release"] == some [.nodename, .release]
#guard parseFields ["-os", "--operating-system"] == some [.kernelName, .operatingSystem]
#guard parseFields ["-ao"] == some fieldOrder
#guard parseFields ["--all", "-x"] == none
#guard parseFields ["-"] == none

def readField : Field → IO String
  | .kernelName => kernelValue "ostype"
  | .nodename => kernelValue "hostname"
  | .release => kernelValue "osrelease"
  | .kernelVersion => kernelValue "version"
  | .machine => pure architecture
  | .operatingSystem => pure "GNU/Linux"

end Uname

/-- Usage: `uname [-asnrvmo]`. Select the operating system with `-o` or `--operating-system`. -/
def runUname : Applet := linuxApplet "uname [-asnrvmo]" fun args => do
  let some fields := Uname.parseFields args | usageError
  IO.println (" ".intercalate (← fields.mapM Uname.readField))
  return exitOk

abbrev UnameApplet := AppletTag "uname" runUname

end Lutils
