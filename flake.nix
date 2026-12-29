{
  description = "llparse: LLVM TableGen tables, pinned benchmark toolchains and DynamoRIO";

  # Both inputs are channel release tarballs (releases.nixos.org, where
  # channels.nixos.org redirects) at the revisions flake.lock pinned before,
  # so nothing is fetched from GitHub and the store paths stay put. LLVM 23
  # is only on the unstable branch so far; flake.lock pins the
  # revision. DynamoRIO and its client stay on the nixpkgs 26.05 revision
  # they were first built with, so their store paths and the client's bytes,
  # which benchmark cache keys hash, do not move with the tables.
  inputs.nixpkgs.url = "https://releases.nixos.org/nixos/unstable/nixos-26.11pre1078696.4975466d3247/nixexprs.tar.xz";
  inputs.nixpkgs-dynamorio.url = "https://releases.nixos.org/nixos/26.05/nixos-26.05.12250.f3a73bcf5d1c/nixexprs.tar.xz";

  outputs =
    { self, nixpkgs, nixpkgs-dynamorio, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      # The compilers of `scripts/bench.py --toolchain llvmNN`: clang and
      # clang++ with Nix's wrapper (and through it binutils' objdump and
      # ld), llc and opt. Nothing else builds them.
      benchToolchain =
        pkgs: llvm:
        pkgs.symlinkJoin {
          name = "llparse-bench-llvm-${llvm.llvm.version}";
          paths = [
            llvm.clang
            llvm.llvm
          ];
          passthru.llvmVersion = llvm.llvm.version;
        };
      # The compiler of `scripts/bench.py -c gcc`: gcc and g++ with Nix's
      # wrapper and its binutils, which assemble gcc's output. Its libgcc and
      # libstdc++ are those the clang of bench-llvm23 links with, so all
      # configurations link alike.
      benchGcc =
        pkgs: gcc:
        pkgs.symlinkJoin {
          name = "llparse-bench-gcc-${gcc.version}";
          paths = [ gcc ];
          passthru.gccVersion = gcc.version;
        };
      # What `scripts/bench.py` runs to build the llvm-test-suite: CMake
      # configures it, Ninja builds fpcmp and each program's generated
      # inputs, and sqlite3's input generator is a Tcl script (tclsh). They
      # stay out of the compiler packages: those are on the PATH that IR
      # cache keys hash, so adding a tool there would change every key.
      benchBuildTools =
        pkgs:
        pkgs.symlinkJoin {
          name = "llparse-bench-build-tools";
          paths = [
            pkgs.cmake
            pkgs.ninja
            pkgs.tcl
          ];
        };
      # The PATH of every process `scripts/bench.py` starts but the host's
      # perf, git and nix (doc/bench.md, "PATH"): the shell and the tools
      # the suites' build and setup steps run, util-linux's wrappers in
      # front of each program, and the tools that check its output. The
      # compilers come first, from their own package. Pinned here, every
      # machine runs the same programs, and their store paths, which the
      # runtime and IR keys hash with PATH, are the same everywhere.
      benchPath =
        pkgs:
        pkgs.symlinkJoin {
          name = "llparse-bench-path";
          paths = [
            pkgs.bashNonInteractive
            pkgs.coreutils
            pkgs.diffutils
            pkgs.findutils
            pkgs.gnugrep
            pkgs.gnused
            pkgs.gawk
            pkgs.gnutar
            pkgs.gzip
            pkgs.bzip2
            pkgs.xz
            pkgs.zstd
            pkgs.util-linux
            pkgs.gnumake
            pkgs.cmake
            pkgs.ninja
            pkgs.tcl
            pkgs.valgrind
          ];
        };
      dynamorio = import ./tools/dynamorio {
        pkgs = nixpkgs-dynamorio.legacyPackages.x86_64-linux;
      };
    in
    {
      packages = nixpkgs.lib.genAttrs systems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          # Keep the tool and its .td inputs on the same LLVM release.
          llvm = pkgs.llvmPackages_23;
          tblgen = llvm.tblgen;
          targetTables = target: name:
            pkgs.runCommand "llparse-${name}-tables-${tblgen.version}"
              {
                nativeBuildInputs = [ tblgen ];
                passthru.llvmVersion = tblgen.version;
              }
              ''
                export LC_ALL=C
                mkdir -p "$out"
                cd ${tblgen.src}/llvm
                llvm-tblgen --dump-json -I include -I lib/Target/${target} \
                  lib/Target/${target}/${target}.td > "$out/${name}.json"
                # The instruction descriptions, with the memory and side
                # effects LLVM infers from patterns, which the dump lacks.
                llvm-tblgen -gen-instr-info -I include -I lib/Target/${target} \
                  lib/Target/${target}/${target}.td > "$out/${target}GenInstrInfo.inc"
                echo ${tblgen.version} > "$out/llvm-version"
              '';
          tables = targetTables "X86" "x86";
        in
        {
          # What `make generated` builds (x86/llvmtables/README).
          default = tables;
          tablegen = tables;
          tablegen-aarch64 = targetTables "AArch64" "aarch64";
          # The earlier name of the same package.
          x86-tables = tables;
          # LLVM 21.1.8 made the IR and the llc baseline of every
          # doc/benchmark_log.md entry before 2026-10-29; 23.1.0, the
          # release of the tables, is bench.py's default.
          bench-llvm21 = benchToolchain pkgs pkgs.llvmPackages_21;
          bench-llvm23 = benchToolchain pkgs llvm;
          # GCC 15.3.0, a third reference next to llpc and llc.
          bench-gcc = benchGcc pkgs pkgs.gcc15;
          bench-build-tools = benchBuildTools pkgs;
          # GNU Make, for a writable external build configured for Makefiles
          # when the shell has none; the bench devShell has it from stdenv.
          bench-make = pkgs.symlinkJoin {
            name = "llparse-bench-make";
            paths = [ pkgs.gnumake ];
          };
        }
        # The binary instrumentation of `scripts/bench.py --profiler bolt`
        # (doc/bench.md), which works on Linux ELF files only.
        // pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          bolt = llvm.bolt;
          bench-path = benchPath pkgs;
        }
        // pkgs.lib.optionalAttrs (system == "x86_64-linux") {
          # bench.py's default instruction profiler (tools/dynamorio).
          dynamorio = dynamorio.joined;
        }
      );

      apps.x86_64-linux.dynamorio = dynamorio.app;

      devShells = nixpkgs.lib.genAttrs systems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.bashInteractive
              pkgs.python3
              pkgs.uv
            ];
          };

          # The pinned compilers of bench.py's default on PATH, for running
          # llc, clang or scripts/bench_diff.py by hand; cc is the same clang.
          # CMake, Ninja and tclsh build the llvm-test-suite, so bench.py
          # runs from here as well.
          bench = (pkgs.mkShell.override { stdenv = pkgs.llvmPackages_23.stdenv; }) {
            packages = [
              self.packages.${system}.bench-llvm23
              self.packages.${system}.bench-build-tools
            ];
          };
        }
        // pkgs.lib.optionalAttrs (system == "x86_64-linux") {
          # DynamoRIO's SDK and tools, for developing the client.
          dynamorio = dynamorio.shell;

          # Linking and running AArch64 Linux programs on this machine, for
          # the run tests, scripts/aarch64_run.py: the cross compiler
          # driver of GCC with glibc as linker (it adds the C runtime and
          # libraries), static glibc, qemu-aarch64 and the pinned LLVM.
          # Apart from the other shells, so that they do not grow.
          aarch64 =
            let
              cross = pkgs.pkgsCross.aarch64-multiplatform;
            in
            pkgs.mkShell {
              packages = [
                pkgs.qemu-user
                cross.stdenv.cc
                self.packages.${system}.bench-llvm23
              ];
              LINDWURM_AARCH64_LINUX_CC = "${cross.stdenv.cc}/bin/${cross.stdenv.cc.targetPrefix}cc";
              LINDWURM_AARCH64_LINUX_STATIC = "${cross.glibc.static}/lib";
            };
        }
      );
    };
}
