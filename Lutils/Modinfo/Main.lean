-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Compression
import Lutils.Shared.TextApplet

namespace Lutils
namespace Modinfo

private def shortcuts := [
  ("-n", "filename"), ("-a", "author"), ("-d", "description"),
  ("-l", "license"), ("-p", "parm")]

/-- The last explicit field precedes the shortcuts in their display order. -/
def fields (flags : List String) (field : Option String) : List String :=
  let chosen := shortcuts.filterMap fun pair =>
    if flags.contains pair.1 then some pair.2 else none
  if let some key := field then key :: chosen
  else if !chosen.isEmpty then chosen
  else shortcuts.map Prod.snd ++
    ["version", "alias", "srcversion", "depends", "uts_release", "intree", "vermagic", "firmware"]

/-- Reordering or repeating flags preserves the entire display order. -/
theorem fields_eq_of_mem_iff (flags other : List String) (field : Option String)
    (h : ∀ flag, flag ∈ flags ↔ flag ∈ other) :
    fields flags field = fields other field := by
  have same (flag : String) : flags.contains flag = other.contains flag := by
    apply Bool.eq_iff_iff.mpr
    simpa using h flag
  simp only [fields, same]

structure Query where
  files : List String
  fields : List String
  terminator : String

open scoped TextApplet in
def parseQuery (args : List String) : Except String Query := do
  let opts ← cli% args ["-0", "-a", "-d", "-l", "-p", "-n", "-F" : required]
  let selected := fields opts.flags (opts.options.lookup "-F")
  if opts.operands.isEmpty || selected.contains "" then throw "expected field and file"
  return ⟨opts.operands, selected, if opts.has "-0" then "\x00" else "\n"⟩

#guard (parseQuery ["-p", "-Fold", "-n", "-p", "-F", "parm", "--", "-a"]).toOption.any fun q =>
  q.files == ["-a"] && q.fields == ["parm", "filename", "parm"]
#guard (parseQuery ["-F", "", "m.ko"]).toOption.isNone
#guard (parseQuery ["-n"]).toOption.isNone
#guard match parseQuery ["-F"] with
  | .error msg => msg == "missing value for -F"
  | _ => false

private def recordTerminator : UInt8 := 0
private def fieldNameBoundary : UInt8 := 0x80
private def keyValueSeparator : UInt8 := '='.toNat.toUInt8
private def maxFieldNameBytes : Nat := 255

/-- Only decode field names. Metadata values are byte strings and may repeat. -/
private def moduleRecords (data : ByteArray) (fields : List String) :
    Array (String × ByteArray) := Id.run do
  let mut records := #[]
  let mut key : Option String := none
  let mut start := 0
  for h : i in [:data.size] do
    let byte := data[i]'h.2.1
    if byte == recordTerminator then
      if let some name := key then
        records := records.push (name, data.extract start i)
      key := none
      start := i + 1
    else if key.isNone && byte == fieldNameBoundary then
      start := i + 1
    else if key.isNone && byte == keyValueSeparator && i - start <= maxFieldNameBytes then
      if let some name := String.fromUTF8? (data.extract start i) then
        if fields.contains name then
          key := some name
          start := i + 1
  return records

private def fieldNameWidth : Nat := 15

/-- Stream records in field order, preserving the original bytes within each field. -/
@[specialize] private def report [Monad m] (q : Query) (file : String) (data : ByteArray)
    (text : String → m Unit) (write : ByteArray → m Unit) : m Unit := do
  let records := moduleRecords data q.fields
  let labeled := decide (q.fields.length > 1)
  for name in q.fields do
    let emit (value : ByteArray) : m Unit := do
      if labeled then text (name ++ ":" ++ TextApplet.spaces (fieldNameWidth - name.length))
      write value
      text q.terminator
    if name == "filename" then emit file.toUTF8
    else
      for (key, value) in records do
        if key == name then emit value

private def sample (args : List String) (data : ByteArray) : Option ByteArray := do
  let q ← (parseQuery args).toOption
  let file ← q.files.head?
  let write (bytes : ByteArray) : StateM ByteArray Unit := modify (· ++ bytes)
  return ((report q file data (fun s => write s.toUTF8) write).run ByteArray.empty).2

#guard sample ["-0", "-Falias", "m.ko"]
    (("notalias=x\x00alias=a=b\x00alias=".toUTF8.push 255) ++ "\x00alias=partial".toUTF8) ==
  some (("a=b\x00".toUTF8.push 255).push 0)
#guard sample ["-n", "-Falias", "m.ko"] "filename=other\x00alias=x\x00".toUTF8 ==
  some "alias:          x\nfilename:       m.ko\n".toUTF8
#guard sample ["m.ko"] "alias=x\x00".toUTF8 ==
  some "filename:       m.ko\nalias:          x\n".toUTF8

private def inspectModule (file : String) (q : Query) : IO Unit := do
  let input ← IO.FS.readBinFile file
  let data ← IO.ofExcept ((Compression.detect input).decode input)
  let out ← IO.getStdout
  report q file data out.putStr out.write
  out.flush

end Modinfo

def runModinfo : Applet :=
  TextApplet.run "modinfo [-0] [-a] [-d] [-l] [-p] [-n] [-F FIELD] FILE..." fun args => do
    let q ← IO.ofExcept (Modinfo.parseQuery args)
    let mut code := exitOk
    for path in q.files do
      try Modinfo.inspectModule path q
      catch e =>
        if isBrokenPipe e then throw e
        reportFileError "modinfo" path e
        code := exitFail
    return code

abbrev ModinfoApplet := AppletTag "modinfo" runModinfo

end Lutils
