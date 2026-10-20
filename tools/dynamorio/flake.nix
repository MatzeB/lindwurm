{
  description = "Pinned DynamoRIO profiler for llparse";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      dynamorioUnfixed = pkgs.llvmPackages_21.stdenv.mkDerivation {
        pname = "dynamorio";
        version = "11.3.0-1";
        src = pkgs.fetchFromGitHub {
          owner = "DynamoRIO";
          repo = "dynamorio";
          rev = "release_11.3.0-1";
          hash = "sha256-bPQi2BhXnfxJpPNsFPars4XSj0kXDH7SRLUY37/7qTs=";
        };
        postUnpack = ''
          cp -r ${pkgs.fetchFromGitHub {
            owner = "libbpf";
            repo = "elfutils-mirror";
            rev = "c1058da5a450e33e72b72abb53bc3ffd7f6b361b";
            hash = "sha256-hS0VF1SwkbjOyDhrRmArobrHRnLJQpsKkqbR1fEJ6eI=";
          }}/. $sourceRoot/third_party/elfutils/
          chmod -R u+w $sourceRoot/third_party/elfutils
        '';
        nativeBuildInputs = [ pkgs.cmake pkgs.perl pkgs.python3 pkgs.makeWrapper ];
        buildInputs = [ pkgs.zlib pkgs.lz4 pkgs.snappy pkgs.libunwind ];
        hardeningDisable = [ "all" ];
        env.NIX_CFLAGS_COMPILE = "-fno-builtin";
        cmakeFlags = [
          "-DBUILD_DOCS=OFF" "-DBUILD_TESTS=OFF"
          "-DDISABLE_WARNINGS=ON" "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
        ];
        postInstall = ''
          mkdir -p $out/bin
          makeWrapper $out/bin64/drrun $out/bin/drrun
        '';
        meta.license = pkgs.lib.licenses.bsd3;
      };
      # Upstream installs stock clients without usable extension RUNPATHs.
      dynamorio = pkgs.runCommand "dynamorio-11.3.0-1" {
        nativeBuildInputs = [ pkgs.patchelf pkgs.makeWrapper ];
      } ''
        cp -a ${dynamorioUnfixed} $out
        chmod -R u+w $out
        find $out/ext $out/samples $out/tools -type f -name '*.so' -print0 |
          while IFS= read -r -d $'\0' library; do
            patchelf --add-rpath "$out/ext/lib64/release:$out/lib64/release" "$library"
          done
        rm $out/bin/drrun
        makeWrapper $out/bin64/drrun $out/bin/drrun --add-flags -quiet
      '';
      client = pkgs.llvmPackages_21.stdenv.mkDerivation {
        pname = "dynamorio-instruction-counts";
        version = "0.2";
        src = ./client;
        nativeBuildInputs = [ pkgs.cmake ];
        cmakeFlags = [ "-DDynamoRIO_DIR=${dynamorio}/cmake" ];
        hardeningDisable = [ "all" ];
      };
      launcher = pkgs.writeShellScriptBin "dynamorio" ''
        if [ "''${1-}" = drrun ]; then shift; fi
        exec ${dynamorio}/bin/drrun "$@"
      '';
    in {
      packages.${system} = { inherit dynamorio client; default = pkgs.symlinkJoin {
          name = "llparse-dynamorio-11.3.0-1"; paths = [ dynamorio client ];
        }; };
      apps.${system} = {
        dynamorio = {
          type = "app";
          program = "${launcher}/bin/dynamorio";
          meta.description = "Run the pinned DynamoRIO launcher";
        };
        default = self.apps.${system}.dynamorio;
      };
      devShells.${system}.default = pkgs.mkShell {
        packages = [ dynamorio pkgs.cmake pkgs.ninja pkgs.python3 pkgs.valgrind
          pkgs.llvmPackages_21.clang pkgs.llvmPackages_21.llvm ];
        DynamoRIO_DIR = "${dynamorio}/cmake";
        DYNAMORIO_CLIENT = "${client}/lib/libinstruction_counts.so";
      };
    };
}
