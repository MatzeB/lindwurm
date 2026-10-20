{
  description = "SPEC CPU2006 programs of the redistributable sources, as a bench.py suite";

  # A stable release, independent of llparse's own flake; flake.lock pins
  # the revision.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      nixpkgsRev = nixpkgs.rev or "dirty";

      suite =
        pkgs:
        let
          inherit (pkgs) lib;
          # The compilers the references are made and cross-checked with.
          llvm = pkgs.llvmPackages_21;
          gcc = pkgs.gcc15;
          tools = [
            llvm.clang
            gcc
            pkgs.cmake
            pkgs.ninja
            pkgs.zstd
            pkgs.diffutils
            pkgs.python3
            pkgs.git
            pkgs.curl
            pkgs.unzip
          ];
          specVersion = "0-unstable-2015-06-21";
          redist = pkgs.fetchFromGitHub {
            owner = "miyuki";
            repo = "spec-cpu2006-redist";
            rev = "39effd74541743ddc74d7b27cbbb315790c56d12";
            hash = "sha256-UBB/FXfLxG4UgED9sZLoC664bkTp3MnRaAsPaMO0RNQ=";
          };
          # Of its 840 MB only the SPEC-modified sources and data of the
          # programs the suite builds, and the licenses.
          spec = pkgs.runCommand "spec-cpu2006-redist-modified" { } ''
            mkdir -p $out/modified
            cp -r ${redist}/README* ${redist}/licenses $out/
            for benchmark in 403.gcc 445.gobmk 456.hmmer 462.libquantum; do
              cp -r ${redist}/modified/$benchmark $out/modified/
            done
          '';
          # What CMake reads; check.py and the docs stay out, so that their
          # edits rebuild nothing.
          source = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./CMakeLists.txt
              ./bench.toml
              ./403.gcc
              ./445.gobmk
              ./456.hmmer
              ./462.libquantum
            ];
          };
          configure = flags: ''
            runHook preConfigure
            cmake -G Ninja -S . -B build -DSPEC2006_REDIST_ROOT=${spec} ${flags}
            runHook postConfigure
          '';
          # What to compile with which flags: the compilation database of a
          # configured build, relocated to the output (relative object
          # paths, `directory` "."), the compiler by name. The sources and
          # headers it names are in `spec`; nothing is compiled.
          sources = pkgs.stdenvNoCC.mkDerivation {
            pname = "spec2006redist-sources";
            version = specVersion;
            src = source;
            nativeBuildInputs = [
              llvm.clang
              pkgs.cmake
              pkgs.ninja
            ];
            dontUseCmakeConfigure = true;
            configurePhase = configure ''
              -DCMAKE_C_COMPILER=clang -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
              -DSPEC2006_TESTS=OFF
            '';
            dontBuild = true;
            installPhase = ''
              runHook preInstall
              mkdir -p $out
              build=$PWD/build
              sed -e "s|\"$build\"|\".\"|; s|$build/||g" \
                -e "s|\"[^\" ]*/bin/clang |\"clang |" \
                build/compile_commands.json > $out/compile_commands.json
              if grep -q "$NIX_BUILD_TOP" $out/compile_commands.json; then
                echo "the build directory leaks into the output" >&2
                exit 1
              fi
              runHook postInstall
            '';
          };
          # The tests, their run directories with links to the inputs in
          # `spec`, the references (committed, check.py makes them) and
          # bench.toml. No compiler, no program.
          workload = pkgs.stdenvNoCC.mkDerivation {
            pname = "spec2006redist-workload";
            version = specVersion;
            src = source;
            nativeBuildInputs = [
              pkgs.cmake
              pkgs.ninja
            ];
            dontUseCmakeConfigure = true;
            configurePhase = configure ''
              -DSPEC2006_PROGRAMS=OFF -DSPEC2006_REFERENCE_DIR=$out/reference
            '';
            dontBuild = true;
            installPhase = ''
              runHook preInstall
              mkdir -p $out
              cp -r ${./reference} $out/reference
              cd build
              cp bench.toml $out/
              for test in */*.test; do
                mkdir -p $out/$(dirname $test)
                cp -a $test ''${test%.test} $out/$(dirname $test)/
              done
              if grep -rq "$NIX_BUILD_TOP" $out; then
                echo "the build directory leaks into the output" >&2
                exit 1
              fi
              runHook postInstall
            '';
          };
          # The build directory `scripts/bench.py --external-flake` takes.
          benchmark = pkgs.symlinkJoin {
            name = "spec2006redist-benchmark-${specVersion}";
            paths = [
              sources
              workload
            ];
            passthru = { inherit spec sources workload; };
          };
          # `nix build .#versions` writes the versions of the shell's tools.
          versions = pkgs.runCommand "spec2006redist-versions" { nativeBuildInputs = tools; } ''
            {
              echo "nixpkgs ${nixpkgsRev}"
              clang --version | head -n 1
              gcc --version | head -n 1
              cmake --version | head -n 1
              echo "ninja $(ninja --version)"
              zstd --version
              python3 --version
            } > $out
          '';
          # Run in this directory of the repository: builds the programs
          # with clang into BUILD (default build/), writes the references
          # from two runs that have to agree, then checks a gcc build
          # against them.
          regen-references = pkgs.writeShellScriptBin "regen-references" ''
            set -eu
            if [ ! -f check.py ] || [ ! -d reference ]; then
              echo "regen-references: run it in the suite's directory" >&2
              exit 1
            fi
            build=''${1:-build}
            python3 check.py "$build/clang" --cc clang --update --runs 2
            python3 check.py "$build/gcc" --cc gcc
          '';
        in
        {
          inherit
            benchmark
            sources
            workload
            versions
            ;
          shell = pkgs.mkShellNoCC {
            packages = tools ++ [ regen-references ];
            # Stack protectors and _FORTIFY_SOURCE of the compiler wrappers
            # break the old sources and are no part of the benchmarks.
            hardeningDisable = [ "all" ];
            SPEC2006_REDIST_ROOT = spec;
            SPEC2006_REDIST_NIXPKGS = nixpkgsRev;
          };
        };
    in
    {
      packages = forSystems (
        pkgs:
        let
          s = suite pkgs;
        in
        {
          inherit (s)
            benchmark
            sources
            workload
            versions
            ;
          default = s.benchmark;
        }
      );
      devShells = forSystems (pkgs: {
        default = (suite pkgs).shell;
      });
    };
}
