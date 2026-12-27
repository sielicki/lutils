# SPDX-License-Identifier: Apache-2.0
{
  description = "lutils development and conformance shell";

  inputs.nixpkgs.url = "https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.zst";
  inputs.lean4-nix = {
    url = "github:lenianiva/lean4-nix";
    flake = false;
  };

  outputs = { nixpkgs, lean4-nix, ... }:
    let
      forSystems = f: builtins.mapAttrs (_system: pkgs: f pkgs) nixpkgs.legacyPackages;
    in {
      packages = forSystems (pkgs: {
        test-sources = import ./nix/test-sources.nix { inherit pkgs; };
      } // pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        lean-llvm = import ./nix/lean-llvm.nix { inherit pkgs lean4-nix; };
      });
      devShells = forSystems (pkgs: {
        default = pkgs.mkShell {
          LUTILS_TEST_SOURCES = import ./nix/test-sources.nix { inherit pkgs; };
          LUTILS_BUSYBOX_BIN = "${pkgs.busybox}/bin";
          LUTILS_GNU_BIN = "${pkgs.coreutils}/bin";
          LUTILS_UUTILS_BIN = "${pkgs.uutils-coreutils}/bin";
          LUTILS_FINDUTILS_BIN = "${pkgs.findutils}/bin";
          LUTILS_DIFFUTILS_BIN = "${pkgs.diffutils}/bin";
          LUTILS_SED_BIN = "${pkgs.gnused}/bin";
          LUTILS_GREP_BIN = "${pkgs.gnugrep}/bin";
          LUTILS_UTIL_LINUX_BIN = "${pkgs.util-linux}/bin";
          LUTILS_PROCPS_BIN = "${pkgs.procps}/bin";
          LUTILS_UUTILS_PROCPS_BIN = "${pkgs.uutils-procps}/bin";
          LUTILS_ACL_BIN = "${pkgs.acl}/bin";
          LUTILS_HOSTNAME_BIN = "${pkgs.hostname}/bin";
          LUTILS_SHADOW_BIN = "${pkgs.shadow}/bin";
          LUTILS_SU_BIN = "${pkgs.shadow.su}/bin";
          LUTILS_TAR_BIN = "${pkgs.gnutar}/bin";
          LUTILS_PLOCATE_BIN = "${pkgs.plocate}/bin";
          packages = with pkgs; [
            coreutils
            uutils-coreutils
            python3
            uv
            perl
            findutils
            diffutils
            gnused
            gnugrep
            util-linux
            procps
            uutils-procps
            acl
            hostname
            shadow
            gnutar
            plocate
          ];
        };
      });
    };
}
