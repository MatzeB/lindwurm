{
  description = "A split LLVM IR benchmark suite for bench.py integration tests";

  inputs.nixpkgs.url = "https://releases.nixos.org/nixos/26.05/nixos-26.05.12250.f3a73bcf5d1c/nixexprs.tar.xz";

  outputs =
    { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      sources = pkgs.runCommand "llparse-example-sources" { } ''
        mkdir -p "$out"
        cp ${./hello.ll} "$out/hello.ll"
        cp ${./compile_commands.json} "$out/compile_commands.json"
        substituteInPlace "$out/compile_commands.json" \
          --replace-fail '"directory": "."' "\"directory\": \"$out\""
        # Retained link metadata must never trigger a native build in the store.
        cat > "$out/build.ninja" <<'NINJA'
        build program/hello: C_EXECUTABLE_LINKER__hello_Release
          LINK_LIBRARIES = -lm
        NINJA
      '';
      # runCommand uses stdenvNoCC: neither the sources nor a compiler is an
      # input of this derivation. The committed oracle is copied unchanged.
      workload = pkgs.runCommand "llparse-example-workload" { } ''
        mkdir -p "$out/program/Output/nested"
        cp ${./hello.test} "$out/program/hello.test"
        cp ${./hello.reference_output} "$out/program/hello.reference_output"
        echo prepared > "$out/program/Output/nested/input"
      '';
      benchmark = pkgs.symlinkJoin {
        name = "llparse-example-benchmark";
        paths = [ sources workload ];
        postBuild = ''
          # Exercise an equivalent join with a relative directory symlink too.
          rm -r "$out/program"
          ln -s "$(realpath --relative-to="$out" ${workload}/program)" "$out/program"
        '';
      };
    in
    {
      packages.${system} = {
        inherit sources workload benchmark;
        default = benchmark;
      };
      devShells.${system}.default = pkgs.mkShellNoCC {
        packages = [
          pkgs.python3
          pkgs.llvmPackages_21.clang
          pkgs.llvmPackages_21.llvm
          pkgs.gcc
          pkgs.diffutils
        ];
        hardeningDisable = [ "all" ];
      };
    };
}
