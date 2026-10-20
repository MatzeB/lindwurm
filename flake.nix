{
  description = "Reproducible LLVM TableGen JSON for llparse's x86 backend";

  # LLVM 23 is only on the unstable branch so far; flake.lock pins the
  # revision.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
    in
    {
      packages = nixpkgs.lib.genAttrs systems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          # Keep the tool and its .td inputs on the same LLVM release.
          llvm = pkgs.llvmPackages_23;
          tblgen = llvm.tblgen;
          tables =
            pkgs.runCommand "llparse-x86-tables-${tblgen.version}"
              {
                nativeBuildInputs = [ tblgen ];
                passthru.llvmVersion = tblgen.version;
              }
              ''
                export LC_ALL=C
                mkdir -p "$out"
                cd ${tblgen.src}/llvm
                llvm-tblgen --dump-json -I include -I lib/Target/X86 \
                  lib/Target/X86/X86.td > "$out/x86.json"
                # The instruction descriptions, with the memory and side
                # effects LLVM infers from patterns, which the dump lacks.
                llvm-tblgen -gen-instr-info -I include -I lib/Target/X86 \
                  lib/Target/X86/X86.td > "$out/X86GenInstrInfo.inc"
                echo ${tblgen.version} > "$out/llvm-version"
              '';
        in
        {
          default = tables;
          x86-tables = tables;
        }
        # The binary instrumentation of `scripts/bench.py --profiler bolt`
        # (doc/bench.md), which works on Linux ELF files only.
        // pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux { bolt = llvm.bolt; }
      );
    };
}
