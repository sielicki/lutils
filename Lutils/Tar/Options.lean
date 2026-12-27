-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.UnixTime
import Lutils.Shared.Substitution
import Lutils.Shared.Compression
import Lutils.Tar.Selection
import Lutils.Tar.Path

namespace Lutils.Tar

structure Transform where
  regex : SedRegex
  replacement : Array SedPart
  replaceAll : Bool

private def parseTransform (script : String) : Except String Transform := do
  let 's' :: delim :: body := script.toList | throw "expected a substitution"
  let (pattern, rest) ← sedField delim body
  let (replacement, flags) ← sedField delim rest
  unless flags.isEmpty || flags == ['g'] do throw "unsupported transform flags"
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
  inputs : List (MatchMode × MemberInput) := []
  matching : MatchMode := {}
  strip : Nat := 0
  top : Option MemberPath := none
  extractOnly : Bool := false
  samePermissions : Bool := false
  touch : Bool := false
  showTransformed : Bool := false
  transforms : List Transform := []
  owner : Option Nat := none
  group : Option Nat := none

private def Options.addInput (opts : Options) (input : MemberInput) : Options :=
  {opts with inputs := (opts.matching, input) :: opts.inputs}

def Options.names (opts : Options) : List String :=
  opts.inputs.filterMap fun
    | (_, .name value) => some value
    | _ => none

def Options.transform (opts : Options) (original : String) : Except String String :=
  opts.transforms.foldlM (fun name t => do
    return (← sedReplace name t.regex t.replacement t.replaceAll).getD name) original

/-- Later transformations see the name produced by every earlier one. -/
theorem Options.transform_append (opts : Options) (more : List Transform) (original : String) :
    ({ opts with transforms := opts.transforms ++ more }).transform original =
      (do
        let name ← opts.transform original
        ({ opts with transforms := more }).transform name) := by
  simp only [Options.transform, List.foldlM_append]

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
  | "--same-permissions" | "--preserve-permissions" => "-p"
  | "--touch" => "-m"
  | "--file" => "-f"
  | "--files-from" => "-T"
  | "--exclude-from" => "-X"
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
  | 'p' => .ok {opts with extractOnly := true, samePermissions := true}
  | 'm' => .ok {opts with extractOnly := true, touch := true}
  | 'v' => .ok {opts with verbose := true}
  | 'z' => .ok {opts with codec := .gzip}
  | 'j' => .ok {opts with codec := .bzip2}
  | 'J' => .ok {opts with codec := .xz}
  | 'a' => .ok {opts with auto := true}
  | _ => .error s!"unsupported tar option {arg}"

private def setPath (opts : Options) (c : Char) (value : String) : Except String Options :=
  if c == 'f' then .ok {opts with archive := value}
  else if c == 'T' || c == 'X' then .ok (opts.addInput (.fromFile value (c == 'X')))
  else if opts.directory.isSome then .error "only one -C is supported"
  else .ok {opts with directory := some value}

/-- Traditional flags take paths from subsequent arguments. With a leading dash,
an attached path consumes the rest of the cluster. -/
private def parseFlags (arg : String) (traditional : Bool) (opts : Options)
    (args : List String) : List Char → Except String (Options × List String)
  | [] => .ok (opts, args)
  | c :: flags =>
    if c == 'f' || c == 'C' || c == 'T' || c == 'X' then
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

private def setMtime (opts : Options) (stamp : UnixTime) : Except String Options :=
  if stamp.seconds < 0 then .error "expected a nonnegative modification time"
  else .ok {opts with mtime := some stamp.seconds.toNat}

structure ParseResult where
  options : Options
  afterNow : Option (List String) := none

/-- Only an explicit "now" requires a clock read. Pause at that argument so
repeated timestamps and errors are handled in command-line order. -/
def parse (args : List String) (resume : Option (Options × UnixTime) := none) :
    Except String ParseResult := do
  let mut opts ← match resume with
    | none => pure ({} : Options)
    | some (prior, stamp) => setMtime prior stamp
  let mut rest := args
  let mut first := resume.isNone
  while !rest.isEmpty do
    let arg := shortOption (rest.headD "")
    rest := rest.tail
    let traditional := first && !arg.startsWith "-"
    first := false
    if arg == "--" then
      for name in rest do opts := opts.addInput (.name name)
      break
    if arg == "-" || (!traditional && !arg.startsWith "-") then
      opts := opts.addInput (.name arg)
      continue
    if arg == "--warning=no-timestamp" || arg == "--sort=name" || arg == "--numeric-owner" then
      continue
    if arg == "--wildcards" || arg == "--no-wildcards" then
      opts := {opts with matching.wildcards := some (arg == "--wildcards")}
      continue
    if arg == "--anchored" || arg == "--no-anchored" then
      opts := {opts with matching.anchored := some (arg == "--anchored")}
      continue
    if arg == "--no-recursion" || arg == "--recursion" then
      opts := {opts with matching.recursive := arg == "--recursion"}
      continue
    if arg == "--no-same-permissions" then
      opts := {opts with extractOnly := true, samePermissions := false}
      continue
    -- Extraction always uses the caller's ownership. Only new directories
    -- have their metadata restored, after all links and files.
    if ["--no-same-owner", "--delay-directory-restore", "--no-overwrite-dir"].contains arg then
      opts := {opts with extractOnly := true}
      continue
    if arg == "--show-transformed-names" then
      opts := {opts with extractOnly := true, showTransformed := true}
      continue
    if arg == "--mode=+w" then
      opts := {opts with writable := true}
      continue
    if arg == "--zstd" then
      opts := {opts with codec := .zstd}
      continue
    let mut option := arg
    if ["--mtime", "--transform", "--owner", "--group", "--strip-components",
        "--strip", "--exclude"].contains arg then
      let value :: more := rest | throw s!"missing argument for {arg}"
      rest := more
      option := arg ++ "=" ++ value
    if option.startsWith "--strip-components=" || option.startsWith "--strip=" then
      let raw := (option.dropWhile (· != '=')).drop 1
      let some count := raw.copy.toNat? | throw "invalid number of components"
      opts := {opts with strip := count, extractOnly := true}
      continue
    if option.startsWith "--one-top-level=" then
      let some dir ← memberPath (option.drop "--one-top-level=".length).copy |
        throw "expected a top-level directory"
      opts := {opts with top := some dir, extractOnly := true}
      continue
    if option.startsWith "--exclude=" then
      opts := opts.addInput (.pattern (option.drop "--exclude=".length).copy)
      continue
    if option.startsWith "--files-from=" || option.startsWith "--exclude-from=" then
      let path := ((option.dropWhile (· != '=')).drop 1).copy
      opts := opts.addInput (.fromFile path (option.startsWith "--exclude-from="))
      continue
    if option.startsWith "--transform=" then
      let rule ← parseTransform (option.drop "--transform=".length).copy
      opts := {opts with transforms := rule :: opts.transforms}
      continue
    if option.startsWith "--owner=" || option.startsWith "--group=" then
      let some n := (option.drop 8).copy.toNat? | throw "expected a numeric owner"
      opts := if option.startsWith "--owner=" then {opts with owner := some n}
        else {opts with group := some n}
      continue
    if option.startsWith "--mtime=" then
      let raw := (option.drop "--mtime=".length).copy
      match ← UnixTime.parse raw with
      | .now => return ⟨opts, some rest⟩
      | .fixed stamp => opts ← setMtime opts stamp
      continue
    let (next, remaining) ← parseShort arg traditional opts rest
    opts := next
    rest := remaining
  if opts.action == ' ' then throw "expected -c, -x or -t"
  if opts.extractOnly && opts.action != 'x' then throw "expected extraction mode"
  if opts.top.isSome && opts.stdout then throw "expected filesystem extraction"
  if opts.action == 'c' && opts.inputs.any (fun
      | (mode, .name _) => !mode.recursive || mode.anchored.isSome
      | _ => true) then throw "unsupported member selection in creation mode"
  if opts.action != 'c' && (opts.owner.isSome || opts.group.isSome || opts.mtime.isSome) then
    throw "unsupported options outside creation mode"
  if opts.action == 't' && !opts.transforms.isEmpty then throw "unsupported transform in list mode"
  if opts.auto && opts.action == 'c' then opts := {opts with codec := archiveSuffix opts.archive}
  return ⟨{opts with inputs := opts.inputs.reverse, transforms := opts.transforms.reverse}, none⟩

#guard match parse ["cf", "out", "--transform=s,a,b,g", "a", "--mtime=now",
    "b", "--transform", "s,b,c,", "--", "-t"] with
  | .ok ⟨prior, some rest⟩ =>
    match parse rest (some (prior, ⟨42, ⟨0, by decide⟩, by decide⟩)) with
    | .ok ⟨opts, none⟩ => opts.mtime == some 42 && opts.names == ["a", "b", "-t"] &&
        (opts.transform "aa").toOption == some "cb"
    | _ => false
  | _ => false
#guard match parse ["-c", "--mtime=@12.5", "--mtime", "@7", "item"] with
  | .ok ⟨opts, none⟩ => opts.mtime == some 7 && opts.names == ["item"]
  | _ => false
#guard match parse ["-t", "--mtime=@-1", "--transform=bad"] with
  | .error msg => msg == "expected a nonnegative modification time"
  | _ => false
#guard (parse ["-t", "--transform=s,a,b,"]).toOption.isNone
#guard (parse ["-c", "--transform=s,a,\\1,"]).toOption.isNone
#guard (parse ["-c", "--transform=s,a,b,p"]).toOption.isNone

#guard match parse ["-xf", "a.tar", "--strip-components", "2", "-Tlist", "-X", "ignore"] with
  | .ok ⟨opts, none⟩ => opts.strip == 2 && match opts.inputs with
    | [(_, .fromFile "list" false), (_, .fromFile "ignore" true)] => true
    | _ => false
  | _ => false
#guard (parse ["-x", "--strip=-1"]).toOption.isNone
#guard (parse ["-x", "--one-top-level=../out"]).toOption.isNone
#guard (parse ["-t", "-T"]).toOption.isNone
#guard (parse ["-c", "--exclude=x", "dir"]).toOption.isNone

#guard (parse ["xmpf", "a.tar"]).toOption.any fun parsed =>
  parsed.options.touch && parsed.options.samePermissions && parsed.options.archive == "a.tar"
#guard (parse ["-xp", "--no-same-permissions"]).toOption.any fun parsed =>
  !parsed.options.samePermissions
#guard (parse ["-c", "--touch"]).toOption.isNone

end Lutils.Tar
