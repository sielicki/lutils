-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_readlink"] private opaque treeLinkBytes (path : @& String) : IO ByteArray

private partial def treeDirectory (root : System.FilePath) (label indent : String)
    : IO (Nat × Nat) := do
  let .ok entries ← root.readDir.toBaseIO | do
    IO.println (label ++ " [error opening dir]")
    return (0, 0)
  IO.println label
  let names := (entries.toList.map (·.fileName)).filter (!·.startsWith ".")
  let count := names.length
  let mut dirs := 0
  let mut files := 0
  for name in names.mergeSort, i in [:count] do
    let path := root / name
    let atEnd := i + 1 == count
    let branch := if atEnd then "└── " else "├── "
    let line := indent ++ branch ++ name
    let md ← path.symlinkMetadata
    if md.type == .dir then
      let next := indent ++ (if atEnd then "    " else "│   ")
      let (subdirs, subfiles) ← treeDirectory path line next
      dirs := dirs + subdirs + 1
      files := files + subfiles
    else
      files := files + 1
      if md.type == .symlink then
        putStr (line ++ " -> ")
        writeStdout ((← treeLinkBytes path.toString).push 10)
      else IO.println line
  return (dirs, files)

def runTree : Applet := TextApplet.run "tree [DIR]..." fun args => do
  let mut dirs := 0
  let mut files := 0
  for root in (if args.isEmpty then ["."] else args) do
    let (subdirs, subfiles) ← treeDirectory root root ""
    dirs := dirs + subdirs
    files := files + subfiles
  IO.println s!"\n{dirs} directories, {files} files"
  return exitOk

abbrev TreeApplet := AppletTag "tree" runTree

end Lutils
