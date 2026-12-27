import Lake
open Lake DSL

-- Release Lean ships a C compiler. The optimized development shell also
-- provides the LLVM backend and mold.
def portableBuild := (get_config? portable).isSome

package lutils where
  version := v!"0.1.0"
  backend := if portableBuild then .c else .llvm
  moreLeancArgs := if portableBuild then #[] else #["-flto=full"]
  moreLinkArgs := if portableBuild then #[] else #["-fuse-ld=mold", "-flto=full"]

require ParseIt from git
  "https://github.com/fgdorais/lean4-parseit" @ "bdb9c8e25e0fab83ddd6eb2f53bf3402adf8b67b"

lean_lib Lutils

target posix pkg : System.FilePath := do
  let src ← inputTextFile (pkg.dir / "native" / "posix.c")
  buildO (pkg.buildDir / "native" / "posix.o") src
    #["-I", (← getLeanIncludeDir).toString] #["-O2", "-fPIC"] "cc"
    (extraDepTrace := getLeanTrace)

target tarNative pkg : System.FilePath := do
  let src ← inputTextFile (pkg.dir / "native" / "tar.c")
  buildO (pkg.buildDir / "native" / "tar.o") src
    #["-I", (← getLeanIncludeDir).toString] #["-O2", "-fPIC"] "cc"
    (extraDepTrace := getLeanTrace)

@[default_target]
lean_exe lutils where
  root := `Main
  moreLinkObjs := #[posix, tarNative]
