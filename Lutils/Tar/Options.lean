-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Substitution

namespace Lutils.Tar

@[extern "lu_date_parts"] private opaque dateParts (value : @& String) : IO String

structure Transform where
  regex : SedRegex
  replacement : Array SedPart
  replaceAll : Bool

private def parseTransform (script : String) : IO Transform := do
  let 's' :: delim :: body := script.toList | throw (IO.userError "expected a substitution")
  let (pattern, rest) ← sedField delim body
  let (replacement, flags) ← sedField delim rest
  unless flags.isEmpty || flags == ['g'] do throw (IO.userError "unsupported transform flags")
  let (parts, group) ← sedParts replacement
  return ⟨(← sedCompile pattern group false), parts, !flags.isEmpty⟩

structure Options where
  action : Char := ' '
  archive : String := "-"
  directory : Option String := none
  stdout : Bool := false
  verbose : Bool := false
  codec : UInt8 := 0
  auto : Bool := false
  writable : Bool := false
  mtime : Option Nat := none
  names : List String := []
  transforms : Array Transform := #[]
  owner : Option Nat := none
  group : Option Nat := none
  wildcards : Bool := false

def Options.transform (opts : Options) (original : String) : IO String := do
  let mut name := original
  for t in opts.transforms do
    if let some result ← sedReplace name t.regex t.replacement t.replaceAll then name := result
  return name

/-- Filter identifiers match native/tar.c. -/
private def archiveSuffix (name : String) : UInt8 :=
  if name.endsWith ".gz" || name.endsWith ".tgz" then 1
  else if name.endsWith ".bz2" || name.endsWith ".tbz2" || name.endsWith ".tbz" then 2
  else if name.endsWith ".xz" || name.endsWith ".txz" then 3
  else if name.endsWith ".zst" then 4
  else 0

def compression (data : ByteArray) : UInt8 :=
  let magic := (data.extract 0 6).toList
  if [0x1f, 0x8b].isPrefixOf magic then 1
  else if [66, 90, 104].isPrefixOf magic then 2
  else if magic == [0xfd, 55, 122, 88, 90, 0] then 3
  else if [0x28, 0xb5, 0x2f, 0xfd].isPrefixOf magic then 4
  else 0

@[extern "lu_tar_filter"] opaque filterBytes (data : @& ByteArray)
    (codec : UInt8) (encode : Bool) : IO ByteArray

private def shortOption (arg : String) : String :=
  match arg with
  | "--create" => "-c"
  | "--list" => "-t"
  | "--extract" | "--get" => "-x"
  | "--verbose" => "-v"
  | "--to-stdout" => "-O"
  | "--file" => "-f"
  | "--directory" => "-C"
  | "--gzip" => "-z"
  | "--bzip2" => "-j"
  | "--xz" => "-J"
  | "--auto-compress" => "-a"
  | _ => arg

def parse (args : List String) : IO Options := do
  let mut opts : Options := {}
  let mut rest := args
  let mut first := true
  while !rest.isEmpty do
    let arg := shortOption (rest.headD "")
    rest := rest.tail
    let traditional := first && !arg.startsWith "-"
    first := false
    if arg == "--" then
      opts := {opts with names := rest.reverse ++ opts.names}
      break
    if arg == "-" || (!traditional && !arg.startsWith "-") then
      opts := {opts with names := arg :: opts.names}
      continue
    if arg == "--warning=no-timestamp" || arg == "--sort=name" || arg == "--numeric-owner" then
      continue
    if arg == "--wildcards" then
      -- In create mode, expansion of file operands is performed by the shell.
      opts := {opts with wildcards := true}
      continue
    if arg == "--mode=+w" then
      opts := {opts with writable := true}
      continue
    if arg == "--zstd" then
      opts := {opts with codec := 4}
      continue
    let mut option := arg
    if ["--mtime", "--transform", "--owner", "--group"].contains arg then
      let value :: more := rest | throw (IO.userError s!"missing argument for {arg}")
      rest := more
      option := arg ++ "=" ++ value
    if option.startsWith "--transform=" then
      let rule ← parseTransform (option.drop "--transform=".length).copy
      opts := {opts with transforms := opts.transforms.push rule}
      continue
    if option.startsWith "--owner=" || option.startsWith "--group=" then
      let some n := (option.drop 8).copy.toNat? | throw (IO.userError "expected a numeric owner")
      opts := if option.startsWith "--owner=" then {opts with owner := some n}
        else {opts with group := some n}
      continue
    if option.startsWith "--mtime=" then
      let raw := (option.drop "--mtime=".length).copy
      let value := if raw.endsWith " UTC" then (raw.dropEnd 4).copy ++ "Z" else raw
      let some seconds := ((← dateParts value).splitOn " ").head?.bind String.toNat?
        | throw (IO.userError "expected a nonnegative modification time")
      opts := {opts with mtime := some seconds}
      continue
    let arg := if arg.startsWith "--file=" then "-f" ++ (arg.drop "--file=".length).copy
      else if arg.startsWith "--directory=" then "-C" ++ (arg.drop "--directory=".length).copy
      else arg
    let mut flags := if traditional then arg.toList else arg.toList.tail
    while !flags.isEmpty do
      let c := flags.headD ' '
      flags := flags.tail
      match c with
      | 'x' | 't' | 'c' =>
          if opts.action != ' ' && opts.action != c then
            throw (IO.userError "conflicting tar operations")
          opts := {opts with action := c}
      | 'O' => opts := {opts with stdout := true}
      | 'v' => opts := {opts with verbose := true}
      | 'z' => opts := {opts with codec := 1}
      | 'j' => opts := {opts with codec := 2}
      | 'J' => opts := {opts with codec := 3}
      | 'a' => opts := {opts with auto := true}
      | 'f' | 'C' =>
          let mut value := ""
          if !traditional && !flags.isEmpty then
            value := String.ofList flags
            flags := []
          else
            let v :: tail := rest | throw (IO.userError s!"missing argument for -{c}")
            rest := tail
            value := v
          if c == 'f' then opts := {opts with archive := value}
          else
            if opts.directory.isSome then throw (IO.userError "only one -C is supported")
            opts := {opts with directory := some value}
      | _ => throw (IO.userError s!"unsupported tar option {arg}")
  if opts.action == ' ' then throw (IO.userError "expected -c, -x or -t")
  if opts.action != 'c' && (opts.wildcards || !opts.transforms.isEmpty || opts.owner.isSome ||
      opts.group.isSome || opts.mtime.isSome) then
    throw (IO.userError "unsupported options outside creation mode")
  if opts.auto && opts.action == 'c' then opts := {opts with codec := archiveSuffix opts.archive}
  return {opts with names := opts.names.reverse}

end Lutils.Tar
