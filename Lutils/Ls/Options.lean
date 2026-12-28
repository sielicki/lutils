-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Glob

namespace Lutils

inductive LsSort where
  | name | time | size | extension | version
  deriving BEq

inductive LsFormat where
  | auto | one | columns | long | compact
  deriving BEq

inductive LsFollow where
  | auto | arguments | always
  deriving BEq

inductive LsIndicator where
  | none | slash | fileType | classify
  deriving BEq, DecidableEq

/-- A wildcard at the beginning of a pattern cannot consume a leading dot. -/
private def lsPattern (raw : String) : String → Bool :=
  let pattern := Glob.compile raw
  let hidden := raw.startsWith "."
  fun name => (hidden || !name.startsWith ".") && pattern.matches name.toUTF8

structure LsOpts where
  all : Bool := false
  almostAll : Bool := false
  ignoreBackups : Bool := false
  hidePatterns : List (String → Bool) := []
  ignorePatterns : List (String → Bool) := []
  format : LsFormat := .auto
  indicator : LsIndicator := .none
  follow : LsFollow := .auto
  directory : Bool := false
  recursive : Bool := false
  reverse : Bool := false
  groupDirs : Bool := false
  zero : Bool := false
  shellQuote : Bool := false
  sortBy : LsSort := .name
  files : List String := []

inductive LsError where
  | invalidOption (name : String)

private def LsOpts.short (o : LsOpts) : Char → Except LsError LsOpts
  | 'a' => .ok { o with all := true }
  | 'A' => .ok { o with almostAll := true }
  | 'B' => .ok { o with ignoreBackups := true }
  | '1' => .ok (if o.format == .long then o else { o with format := .one })
  | 'C' => .ok { o with format := .columns }
  | 'l' => .ok { o with format := .long }
  | 'p' => .ok { o with indicator := .slash }
  | 'F' => .ok { o with indicator := .classify }
  | 'd' => .ok { o with directory := true }
  | 'H' => .ok { o with follow := .arguments }
  | 'L' => .ok { o with follow := .always }
  | 'R' => .ok { o with recursive := true }
  | 'r' => .ok { o with reverse := true }
  | 't' => .ok { o with sortBy := .time }
  | 'S' => .ok { o with sortBy := .size }
  | 'X' => .ok { o with sortBy := .extension }
  | 'v' => .ok { o with sortBy := .version }
  | c => .error (.invalidOption (String.singleton c))

private def LsOpts.applyOption (o : LsOpts) (arg : String) : Except LsError LsOpts :=
  if arg.startsWith "--" then
    match arg with
    | "--all" => o.short 'a'
    | "--almost-all" => o.short 'A'
    | "--ignore-backups" => o.short 'B'
    | "--indicator-style=slash" => o.short 'p'
    | "--indicator-style=none" | "--classify=never" => .ok { o with indicator := .none }
    | "--file-type" | "--indicator-style=file-type" => .ok { o with indicator := .fileType }
    | "--classify" | "--classify=always" | "--indicator-style=classify" => o.short 'F'
    | "--color=never" => .ok o
    | "--directory" => o.short 'd'
    | "--dereference-command-line" => o.short 'H'
    | "--dereference" => o.short 'L'
    | "--recursive" => o.short 'R'
    | "--reverse" => o.short 'r'
    | "--sort=extension" => o.short 'X'
    | "--sort=size" => o.short 'S'
    | "--sort=time" => o.short 't'
    | "--sort=version" => o.short 'v'
    | "--group-directories-first" => .ok { o with groupDirs := true }
    | "--zero" => .ok { o with zero := true, shellQuote := false }
    | "--quoting-style=shell-always" => .ok { o with shellQuote := true }
    | _ =>
      if let some value := arg.dropPrefix? "--hide=" then
        .ok { o with hidePatterns := lsPattern value.copy :: o.hidePatterns }
      else if let some value := arg.dropPrefix? "--ignore=" then
        .ok { o with ignorePatterns := lsPattern value.copy :: o.ignorePatterns }
      else .error (.invalidOption arg)
  else arg.toList.tail.foldlM LsOpts.short o

def isLsOption (arg : String) : Bool := arg != "-" && arg.startsWith "-"

def parseLs (args : List String) : Except LsError LsOpts :=
  let (before, positional) := splitDoubleDash args
  let (flags, files) := before.partition isLsOption
  match flags.foldlM LsOpts.applyOption {} with
  | .ok opts => .ok { opts with files := files ++ positional }
  | .error err => .error err

/-- Options can be interspersed with filenames. Keep all other arguments in
their original order, including every name after the first separator. -/
theorem parseLs_files (args : List String) (opts : LsOpts) (h : parseLs args = .ok opts) :
    opts.files = (splitDoubleDash args).1.filter (not ∘ isLsOption) ++ (splitDoubleDash args).2 := by
  cases parts : splitDoubleDash args with
  | mk before positional =>
    simp only [parseLs, parts, List.partition_eq_filter_filter] at h
    split at h <;> cases h <;> rfl

#guard match parseLs ["first", "-1p", "-", "--all", "last", "-CF", "--", "-l", "--"] with
  | .ok opts => opts.files == ["first", "-", "last", "-l", "--"] &&
      opts.all && opts.format == .columns && opts.indicator == .classify
  | _ => false
#guard match parseLs ["--classify", "-St", "--indicator-style=none"] with
  | .ok { sortBy := .time, indicator := .none, .. } => true
  | _ => false
#guard match parseLs ["-al?", "--bad"] with
  | .error (.invalidOption "?") => true
  | _ => false
#guard match parseLs ["-a?", "-l"] with
  | .error (.invalidOption "?") => true
  | _ => false
#guard match parseLs ["-l1HF", "--dereference", "--file-type"] with
  | .ok { format := .long, follow := .always, indicator := .fileType, .. } => true
  | _ => false
#guard match parseLs ["-1t", "--sort=version", "tree"] with
  | .ok { sortBy := .version, files := ["tree"], .. } => true
  | _ => false

/-- Hidden names are visible with -a or -A. Only --ignore and -B still apply then. -/
def LsOpts.visible (o : LsOpts) (name : String) : Bool :=
  let showHidden := o.all || o.almostAll
  (showHidden || !name.startsWith ".") &&
    !(o.ignoreBackups && name.endsWith "~") &&
    (showHidden || !o.hidePatterns.any (· name)) &&
    !o.ignorePatterns.any (· name)

#guard LsOpts.visible { almostAll := true, hidePatterns := [lsPattern "a*"] } "alpha"
#guard !(LsOpts.visible { almostAll := true, ignorePatterns := [lsPattern "a*"] } "alpha")
#guard LsOpts.visible { all := true, ignorePatterns := [lsPattern "*"] } ".alpha"

end Lutils
