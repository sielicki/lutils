-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

open System (FilePath)

/-- Depth-first traversal of a tree. Do not descend into symbolic links. -/
partial def walkEntries (path : FilePath) (visit : FilePath → IO.FS.Metadata → IO Unit)
    (depth : Option Nat := none) : IO Unit := do
  let md ← path.symlinkMetadata
  visit path md
  if md.type != .dir || depth == some 0 then return
  for entry in ← path.readDir do
    walkEntries entry.path visit (depth.map Nat.pred)

end Lutils
