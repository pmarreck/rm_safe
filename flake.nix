{
  description = "rm-safe: a safer rm that moves files to the trash (luajit + portable bash)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # Isolate the Elm 0.19.2 toolchain from the native CLI pin.
    frontend.url = "github:NixOS/nixpkgs/2786a2a72088ecf32aea5b3ec52099e6a7cff78f";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, frontend, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; };
        elmPkgs = frontend.legacyPackages.${system};
        lib = pkgs.lib;

        # rm-safe itself needs NOTHING but a bare luajit: bin/rm-safe reaches the
        # filesystem through its own FFI shim rather than luafilesystem.
        # luafilesystem survives only as a TEST dependency -- bin/test/fs_shim_test
        # diffs the shim against real lfs, which is the independent oracle that
        # keeps the shim honest. Never put luajitWithLfs on a runtime path.
        luajitWithLfs = pkgs.luajit.withPackages (ps: [ ps.luafilesystem ]);

        # g-prefixed GNU tools (mirrors ~/.config/nix/flake.nix): coreutils-prefixed
        # gives g* coreutils; this adds gsed/ggrep/gfind/gawk.
        gnuPrefixed = pkgs.runCommand "rm-safe-gnu-prefixed" { } ''
          mkdir -p $out/bin
          ln -s ${pkgs.gnused}/bin/sed     $out/bin/gsed
          ln -s ${pkgs.gnugrep}/bin/grep   $out/bin/ggrep
          ln -s ${pkgs.findutils}/bin/find $out/bin/gfind
          ln -s ${pkgs.gawk}/bin/awk       $out/bin/gawk
        '';

        # Runtime tools both impls may shell out to.
        runtimeDeps = [
          pkgs.coreutils-prefixed gnuPrefixed pkgs.gawk
          pkgs.gum pkgs.fzf pkgs.glib pkgs.trash-cli
        ];

        testDeps = runtimeDeps ++ [ pkgs.bashInteractive pkgs.expect pkgs.coreutils ];

        # macOS ships bash 3.2 as /bin/bash, so rm-safe.bash and every shim must keep
        # working under it. nixpkgs has no bash 3.2; build GNU's final 3.2 release so
        # the bash 3.2 lane runs on Linux too. Its pre-C99 sources need the old
        # dialect and lenient diagnostics from a modern compiler.
        bash32 = pkgs.stdenv.mkDerivation {
          pname = "bash"; version = "3.2.57";
          src = pkgs.fetchurl {
            url = "mirror://gnu/bash/bash-3.2.57.tar.gz";
            hash = "sha256-P6na+F6/NQaPCQzlEoPd7rPHXrW8cLGkp8sFhov+BqQ=";
          };
          # The tarball's y.tab.c predates its patched parse.y, so regenerate the parser.
          nativeBuildInputs = [ pkgs.bison ];
          configureFlags = [ "--without-bash-malloc" "--disable-nls" ];
          # -fcommon: on macOS configure finds no termcap library and builds the bundled
          # one, whose globals readline also defines; pre-C99 code relies on those tentative
          # definitions merging, which clang's default -fno-common turns into a link error.
          env.NIX_CFLAGS_COMPILE = lib.concatStringsSep " " [
            "-std=gnu89" "-fcommon" "-Wno-implicit-function-declaration" "-Wno-implicit-int"
            "-Wno-int-conversion" "-Wno-incompatible-pointer-types" "-Wno-return-mismatch"
          ];
          # Upstream passes non-literal format strings; this is a test interpreter only.
          hardeningDisable = [ "format" ];
          enableParallelBuilding = false;
          doInstallCheck = true;
          installCheckPhase = ''
            test "$($out/bin/bash -c 'echo ''${BASH_VERSINFO[0]}.''${BASH_VERSINFO[1]}')" = 3.2
          '';
        };

        # The check runs everything the devShell does, including the pty-driven
        # gum/fzf picker tests.
        checkDeps = testDeps;
      in {
        packages = rec {
          pages = import ./site/package.nix { inherit pkgs elmPkgs self; };
          rm-safe = pkgs.stdenv.mkDerivation {
            pname = "rm-safe"; version = "5.0";
            src = ./.;
            nativeBuildInputs = [ pkgs.makeWrapper ];
            dontConfigure = true;
            dontBuild = true;
            # Agent hooks recognize the rm shim by the "# rm override shim:" header in its first
            # KiB, so the wrapper that becomes $out/bin/rm must carry it as well.
            doInstallCheck = true;
            installCheckPhase = ''
              test "$(head -c 2 $out/bin/rm)" = '#!'
              head -c 1024 $out/bin/rm | grep -q '^# rm override shim:'
              # The wrapped unlink must find the packaged rm shim beside it and trash a file.
              export HOME=$TMPDIR/check-home XDG_DATA_HOME=$TMPDIR/check-xdg RM_SAFE_TEMP_DIRS=/nonexistent
              # No detached retention maintainer inside the build, and no host volumes in view.
              export RM_SAFE_RETENTION_DAYS=0 RM_SAFE_MOUNTS_FILE=/dev/null RM_SAFE_VOLUMES_DIR=/dev/null/none
              mkdir -p $HOME $XDG_DATA_HOME
              echo smoke > $TMPDIR/unlink-smoke
              $out/bin/unlink $TMPDIR/unlink-smoke
              test ! -e $TMPDIR/unlink-smoke
              test -e $XDG_DATA_HOME/Trash/files/unlink-smoke || test -e $HOME/.Trash/files/unlink-smoke
              # empty-trash runs and lists that entry without deleting it.
              $out/bin/empty-trash --dry-run | grep -q unlink-smoke
              test -e $XDG_DATA_HOME/Trash/files/unlink-smoke || test -e $HOME/.Trash/files/unlink-smoke
            '';
            installPhase = ''
              mkdir -p $out/bin
              cp bin/rm-safe $out/bin/rm-safe-luajit
              cp bin/rm-safe.bash $out/bin/rm-safe.bash
              cp bin/rm $out/bin/rm
              cp bin/rmdir $out/bin/rmdir
              cp bin/find $out/bin/find
              cp bin/truncate $out/bin/truncate
              cp bin/dd $out/bin/dd
              cp bin/unlink $out/bin/unlink
              cp bin/empty-trash $out/bin/empty-trash
              cp bin/empty-trash-logs.bash $out/bin/empty-trash-logs.bash
              makeWrapper ${pkgs.luajit}/bin/luajit $out/bin/rm-safe \
                --add-flags $out/bin/rm-safe-luajit \
                --prefix PATH : ${lib.makeBinPath runtimeDeps}
              wrapProgram $out/bin/rm-safe.bash \
                --prefix PATH : ${lib.makeBinPath (runtimeDeps ++ [ pkgs.bashInteractive ])}
              # Wrap the dispatch shim so it can reach its bundled luajit impl
              # ($out/bin holds rm-safe + rm-safe.bash) and the runtime tools;
              # otherwise it would always fall back to the slower bash impl.
              wrapProgram $out/bin/rm \
                --prefix PATH : ${pkgs.luajit}/bin:$out/bin:${lib.makeBinPath (runtimeDeps ++ [ pkgs.bashInteractive ])}
              # The wrapper replaces the shim at $out/bin/rm; give it the shim's header.
              sed -i '1a # rm override shim: Nix wrapper that runs .rm-wrapped, the rm_safe shim' $out/bin/rm
              wrapProgram $out/bin/rmdir \
		--set REAL_FIND ${pkgs.findutils}/bin/find \
                --prefix PATH : ${pkgs.luajit}/bin:$out/bin:${lib.makeBinPath (runtimeDeps ++ [ pkgs.bashInteractive ])}
              wrapProgram $out/bin/find \
                --set REAL_FIND ${pkgs.findutils}/bin/find \
                --prefix PATH : ${pkgs.luajit}/bin:$out/bin:${lib.makeBinPath (runtimeDeps ++ [ pkgs.bashInteractive ])}
              wrapProgram $out/bin/truncate \
                --set REAL_TRUNCATE ${pkgs.coreutils}/bin/truncate \
                --prefix PATH : ${pkgs.luajit}/bin:$out/bin:${lib.makeBinPath (runtimeDeps ++ [ pkgs.bashInteractive ])}
              wrapProgram $out/bin/dd \
                --set REAL_DD ${pkgs.coreutils}/bin/dd \
                --prefix PATH : ${pkgs.luajit}/bin:$out/bin:${lib.makeBinPath (runtimeDeps ++ [ pkgs.bashInteractive ])}
              # unlink runs the rm shim beside it ($out/bin/rm, the wrapper above).
              wrapProgram $out/bin/unlink \
                --prefix PATH : ${lib.makeBinPath (runtimeDeps ++ [ pkgs.bashInteractive ])}
              # empty-trash uses date, stat, du and awk; GNU's, so its behavior is the same on
              # every host the package runs on.
              wrapProgram $out/bin/empty-trash \
                --prefix PATH : ${lib.makeBinPath [ pkgs.coreutils pkgs.gawk pkgs.bashInteractive ]}
            '';
          };
          rm-safe-bash = pkgs.stdenv.mkDerivation {
            pname = "rm-safe-bash"; version = "5.0";
            src = ./.;
            nativeBuildInputs = [ pkgs.makeWrapper ];
            dontConfigure = true;
            dontBuild = true;
            installPhase = ''
              mkdir -p $out/bin
              cp bin/rm-safe.bash $out/bin/rm-safe-bash-impl
              makeWrapper ${pkgs.bashInteractive}/bin/bash $out/bin/rm-safe-bash \
                --add-flags $out/bin/rm-safe-bash-impl \
                --prefix PATH : ${lib.makeBinPath (runtimeDeps ++ [ pkgs.bashInteractive ])}
            '';
          };
          inherit bash32;
          default = rm-safe;
        };

        devShells.default = pkgs.mkShell {
          packages = [ luajitWithLfs ] ++ testDeps;
          shellHook = ''
            export RM_SAFE_BASH32=${bash32}/bin/bash
            echo "rm-safe dev shell: luajit($(luajit -v 2>&1 | head -1)) + bash $BASH_VERSION"
            echo "run tests: bin/test/run-all"
          '';
        };

        # The package build runs its install check (the rm wrapper keeps the shim's header).
        checks.package = self.packages.${system}.rm-safe;
        checks.elm = import ./site/checks.nix { pkgs = elmPkgs; };
        checks.frontend = import ./site/default.nix { pkgs = elmPkgs; };

        checks.tests = pkgs.runCommand "rm-safe-tests"
          { nativeBuildInputs = checkDeps ++ [ luajitWithLfs pkgs.nodejs ]; }
          ''
            cp -r ${./.} src && chmod -R u+w src && cd src
            # The Linux build sandbox has /bin/sh but no /usr/bin/env, so the
            # committed scripts' '#!/usr/bin/env bash|luajit' shebangs must be
            # rewritten to absolute store paths before they can run.
            patchShebangs bin
            export HOME=$TMPDIR
            # The sandbox has no system bin directories; its own PATH holds only
            # the check's dependencies, so it stands in for them in the shim test.
            export RM_SAFE_TEST_SYSTEM_PATH=$PATH
            # macOS /bin/bash is 3.2; run that lane against the bash 3.2 the flake builds.
            export RM_SAFE_BASH32=${bash32}/bin/bash
            # Replaying the example does not depend on the release stamp.
            node site/test.mjs ${import ./site/package.nix { inherit pkgs elmPkgs; self = {}; }}
            node site/fixture.mjs ${import ./site/package.nix { inherit pkgs elmPkgs; self = {}; }}
            test -e ${import ./site/checks.nix { pkgs = elmPkgs; }}
            bin/test/run-all
            touch $out
          '';
      });
}
