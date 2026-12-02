{
  description = "Development environment for the Rust port of llparse";

  inputs.nixpkgs.url = "https://channels.nixos.org/nixos-26.05/nixexprs.tar.xz";
  # LLVM 23 (the TableGen of the x86 tables) is only on unstable so far: the release of
  # nixos-unstable at nixpkgs 4975466d, the revision the Python repository's tables come from.
  inputs.nixpkgs-llvm.url = "https://releases.nixos.org/nixos/unstable/nixos-26.11pre1078696.4975466d3247/nixexprs.tar.xz";

  outputs = { nixpkgs, nixpkgs-llvm, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      # `nix build .#tablegen --out-link build/gen`: LLVM TableGen's JSON dump of X86.td
      # (x86.json) and its instruction descriptions (X86GenInstrInfo.inc), the input of
      # scripts/generate_x86_tables.py (doc/x86_tables_plan.md).
      packages = forAllSystems (system:
        let
          pkgs = import nixpkgs-llvm { inherit system; };
          tblgen = pkgs.llvmPackages_23.tblgen;
        in
        rec {
          default = tablegen;
          tablegen = pkgs.runCommand "llparse-x86-tables-${tblgen.version}"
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
              llvm-tblgen -gen-instr-info -I include -I lib/Target/X86 \
                lib/Target/X86/X86.td > "$out/X86GenInstrInfo.inc"
              echo ${tblgen.version} > "$out/llvm-version"
            '';
        });

      devShells = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              rustc
              cargo
              rustfmt
              clippy
              rust-analyzer
              uv
            ];

            RUST_SRC_PATH = pkgs.rustPlatform.rustLibSrc;
          };
        });
    };
}
