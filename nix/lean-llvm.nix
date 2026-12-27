# SPDX-License-Identifier: Apache-2.0
# Build only the native compiler with LLVM support. Reuse the matching release's
# Lean libraries, oleans and leanc instead of bootstrapping the standard library.
{ pkgs, lean4-nix }:
let
  manifest = import "${lean4-nix}/manifests/v4.37.1.nix";
  llvm = pkgs.llvmPackages_19;
  source = builtins.fetchGit {
    url = "https://github.com/leanprover/lean4.git";
    ref = "refs/tags/${manifest.tag}";
    inherit (manifest) rev;
    shallow = true;
  };
  native = pkgs.callPackage manifest.bootstrap {
    src = source;
    inherit (llvm) stdenv;
    llvmPackages = llvm;
    # No stage0, stage1 or Lean package build is needed for leancpp.
    buildLeanPackage = null;
    extraCMakeFlags = [
      "-DLLVM=ON"
      "-DLLVM_CONFIG=${llvm.llvm.dev}/bin/llvm-config"
    ];
  };
  compiler = native.leancpp.overrideAttrs (old: {
    buildFlags = old.buildFlags ++ [ "runtime_bc" ];
  });
  archive = pkgs.fetchurl manifest.toolchain.${pkgs.stdenv.hostPlatform.system};
in
llvm.stdenv.mkDerivation {
  pname = "lean-llvm";
  version = pkgs.lib.removePrefix "v" manifest.tag;
  src = archive;
  nativeBuildInputs = [ pkgs.zstd llvm.llvm ];
  buildInputs = [ pkgs.gmp pkgs.libuv pkgs.openssl ];
  dontConfigure = true;
  dontStrip = true;
  dontPatchELF = true;
  buildPhase = ''
    # Lean's archive and the C++ compiler are mutually recursive. Export the
    # symbols used by the interpreter, including ones absent from the main path.
    linkFrontend() {
      c++ -rdynamic -o bin/lean "$@" \
        ${compiler}/lib/temp/libleanmain.a ${compiler}/lib/temp/libleanshell.a \
        -Wl,--start-group -L${compiler}/lib/lean -Llib/lean \
        -lleancpp -lLean -lStd -lInit -lleanrt -Wl,--end-group \
        $(llvm-config --ldflags --libs --system-libs) -lgmp -luv -lssl -lcrypto -lpthread -ldl -lm
    }
    linkFrontend

    # In 4.37.1 ToIR.lean numbers variables and join points independently.
    # Decl.normalizeIds merges those namespaces, so declaring block 1 can
    # redirect uses of variable 1 to a nonexistent variable. EmitLLVM already
    # has separate maps for both. Use the original dense IDs in this backend.
    # Compile only the patched emitter and link it ahead of the release archive.
    emitter=Lean/Compiler/IR/EmitLLVM
    mkdir -p Lean/Compiler/IR
    substitute "${source}/src/$emitter.lean" "$emitter.lean" \
      --replace-fail "  let d := d.normalizeIds -- ensure we don't have gaps in the variable indices" ""
    bin/lean -c emitter.c "$emitter.lean"
    cc -O2 -fPIC -DNDEBUG -DLEAN_EXPORTING -Iinclude -c emitter.c -o emitter.o
    linkFrontend emitter.o
    cp ${compiler}/lib/lean/lean.h.bc lib/lean/
  '';
  installPhase = ''
    mkdir -p "$out"
    mv bin lib include share "$out/"
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    "$out/bin/lean" --features | grep -F '[LLVM]'
    # Exercise an array loop with a join point as well as a simple entry.
    cat > Smoke.lean <<'EOF'
    def keep (xs : Array Nat) := xs.filter (· != 0)
    def main : IO Unit := IO.println (keep #[1, 0, 2])
    EOF
    "$out/bin/lean" -b Smoke.bc Smoke.lean
    llvm-dis Smoke.bc -o /dev/null
  '';
}
