-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.UnixTime
import Lutils.Shared.Substitution
import Lutils.Shared.Compression

namespace Lutils.Tar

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
  codec : Compression := .raw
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

private def archiveSuffix (name : String) : Compression :=
  if name.endsWith ".gz" || name.endsWith ".tgz" then .gzip
  else if name.endsWith ".bz2" || name.endsWith ".tbz2" || name.endsWith ".tbz" then .bzip2
  else if name.endsWith ".xz" || name.endsWith ".txz" then .xz
  else if name.endsWith ".zst" then .zstd
  else .raw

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

private def setSwitch (arg : String) (opts : Options) (c : Char) : Except String Options :=
  match c with
  | 'x' | 't' | 'c' =>
    if opts.action != ' ' && opts.action != c then .error "conflicting tar operations"
    else .ok {opts with action := c}
  | 'O' => .ok {opts with stdout := true}
  | 'v' => .ok {opts with verbose := true}
  | 'z' => .ok {opts with codec := .gzip}
  | 'j' => .ok {opts with codec := .bzip2}
  | 'J' => .ok {opts with codec := .xz}
  | 'a' => .ok {opts with auto := true}
  | _ => .error s!"unsupported tar option {arg}"

private def setPath (opts : Options) (c : Char) (value : String) : Except String Options :=
  if c == 'f' then .ok {opts with archive := value}
  else if opts.directory.isSome then .error "only one -C is supported"
  else .ok {opts with directory := some value}

/-- Traditional flags take paths from subsequent arguments. With a leading dash,
an attached path consumes the rest of the cluster. -/
private def parseFlags (arg : String) (traditional : Bool) (opts : Options)
    (args : List String) : List Char → Except String (Options × List String)
  | [] => .ok (opts, args)
  | c :: flags =>
    if c == 'f' || c == 'C' then
      if !traditional && !flags.isEmpty then
        (setPath opts c (String.ofList flags)).map (·, args)
      else
        match args with
        | [] => .error s!"missing argument for -{c}"
        | value :: rest =>
          (setPath opts c value).bind fun next => parseFlags arg traditional next rest flags
    else
      (setSwitch arg opts c).bind fun next => parseFlags arg traditional next args flags

/-- A dashed cluster can consume at most one following argument, preserving the rest. -/
private theorem dashedFlags_rest (arg : String) (opts next : Options) (args rest : List String)
    (flags : List Char) (h : parseFlags arg false opts args flags = .ok (next, rest)) :
    rest = args ∨ rest = args.tail := by
  induction flags generalizing opts with
  | nil => cases h; exact .inl rfl
  | cons c flags ih =>
    rw [parseFlags.eq_def] at h
    dsimp only at h
    split at h
    · cases flags with
      | nil =>
        cases args with
        | nil => cases h
        | cons value tail =>
          change (setPath opts c value).bind (fun o => parseFlags arg false o tail []) = _ at h
          cases e : setPath opts c value <;> rw [e] at h <;> cases h
          exact .inr rfl
      | cons x xs =>
        cases e : setPath opts c (String.ofList (x :: xs)) <;> rw [e] at h <;> cases h
        exact .inl rfl
    · cases e : setSwitch arg opts c <;> rw [e] at h
      · cases h
      · exact ih _ h

private def parseShort (arg : String) (traditional : Bool) (opts : Options)
    (args : List String) : Except String (Options × List String) :=
  let arg := if arg.startsWith "--file=" then "-f" ++ (arg.drop "--file=".length).copy
    else if arg.startsWith "--directory=" then "-C" ++ (arg.drop "--directory=".length).copy
    else arg
  parseFlags arg traditional opts args (if traditional then arg.toList else arg.toList.tail)

#guard match parseShort "cfC" true {} ["a.tar", "src", "file"] with
  | .ok (o, rest) => o.action == 'c' && o.archive == "a.tar" && o.directory == some "src" &&
      rest == ["file"]
  | _ => false
#guard match parseShort "-cfC" false {} ["a.tar", "src", "file"] with
  | .ok (o, rest) => o.archive == "C" && o.directory.isNone && rest == ["a.tar", "src", "file"]
  | _ => false
#guard match parseShort "-xOf" false {} ["-", "file"] with
  | .ok (o, rest) => o.action == 'x' && o.stdout && o.archive == "-" && rest == ["file"]
  | _ => false
#guard match parseShort "--directory=src" false {} ["-t"] with
  | .ok (o, rest) => o.directory == some "src" && rest == ["-t"]
  | _ => false
#guard (parseShort "-ct" false {} []).toOption.isNone
#guard (parseShort "-C" false {} []).toOption.isNone
#guard (parseShort "-Csrc" false {directory := some "old"} []).toOption.isNone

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
      opts := {opts with codec := .zstd}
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
      let stamp ← UnixTime.resolve raw
      if stamp.seconds < 0 then throw (IO.userError "expected a nonnegative modification time")
      opts := {opts with mtime := some stamp.seconds.toNat}
      continue
    let (next, remaining) ← IO.ofExcept (parseShort arg traditional opts rest)
    opts := next
    rest := remaining
  if opts.action == ' ' then throw (IO.userError "expected -c, -x or -t")
  if opts.action != 'c' && (opts.wildcards || !opts.transforms.isEmpty || opts.owner.isSome ||
      opts.group.isSome || opts.mtime.isSome) then
    throw (IO.userError "unsupported options outside creation mode")
  if opts.auto && opts.action == 'c' then opts := {opts with codec := archiveSuffix opts.archive}
  return {opts with names := opts.names.reverse}

end Lutils.Tar
