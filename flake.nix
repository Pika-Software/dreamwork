{
  description = "dreamwork: LuaLS meta, documentation site and release archive";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      repoUrl = "https://github.com/Pika-Software/dreamwork";
      revision = self.rev or self.dirtyRev or "unknown";
      version = self.shortRev or self.dirtyShortRev or "dev";
    in
    {
      packages = forAllSystems (pkgs:
        let
          inherit (pkgs) lib;
          python = pkgs.python3;

          # only what the scripts read, a README edit does not rebuild everything
          source = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [ ./lua ./meta ./LICENSE ];
          };

          scripts = lib.fileset.toSource {
            root = ./.github/scripts;
            fileset = lib.fileset.fileFilter (file: file.hasExt "py") ./.github/scripts;
          };

          # same settings as the "Check meta" step of .github/workflows/meta.yml
          checkConfig = pkgs.writeText "check.luarc.json" (builtins.toJSON {
            "runtime.version" = "LuaJIT";
            "diagnostics.disable" = [ "lowercase-global" "duplicate-set-field" "duplicate-doc-field" "missing-return" "unused-local" ];
          });
        in
        rec {
          # LuaLS addon: library/ + config.json + README.md, the content of the `meta` branch
          meta = pkgs.runCommand "dreamwork-meta-${version}" { nativeBuildInputs = [ python ]; } ''
            python3 -B ${scripts}/generate_meta.py --source ${source} --output $out \
              --branch main --commit ${revision}
          '';

          # Starlight site: website/ + the API pages generated from the meta, source links point at the commit
          docs = pkgs.buildNpmPackage {
            pname = "dreamwork-docs";
            inherit version;

            src = lib.fileset.toSource {
              root = ./website;
              fileset = lib.fileset.difference ./website (lib.fileset.unions (map lib.fileset.maybeMissing [
                ./website/node_modules ./website/dist ./website/.astro
                ./website/src/content/docs/api ./website/src/generated
              ]));
            };

            npmDeps = pkgs.importNpmLock { npmRoot = ./website; };
            npmConfigHook = pkgs.importNpmLock.npmConfigHook;
            nativeBuildInputs = [ python ];

            preBuild = ''
              python3 -B ${scripts}/generate_docs.py --format starlight --input ${meta} \
                --output src/content/docs/api --sidebar src/generated/api-sidebar.json \
                --repo-url ${repoUrl} --source-ref ${self.rev or "main"}
            '';

            installPhase = ''
              runHook preInstall
              python3 -B ${scripts}/check_site.py dist
              cp -r dist $out
              runHook postInstall
            '';
          };

          # dreamwork-<rev>.zip: lua/ without comments and annotations, lines kept in place
          release = pkgs.runCommand "dreamwork-release-${version}" { nativeBuildInputs = [ python pkgs.luajit ]; } ''
            mkdir -p $out
            python3 -B ${scripts}/build_release.py --source ${source} \
              --output $out/dreamwork-${version}.zip --verify --verbose
          '';

          # LuaLS diagnostics of the generated meta, fails like the workflow does
          meta-check = pkgs.runCommand "dreamwork-meta-check-${version}" {
            nativeBuildInputs = [ python pkgs.lua-language-server ];
          } ''
            export HOME=$TMPDIR
            lua-language-server --check=${meta} --configpath=${checkConfig} \
              --checklevel=Warning --check_format=json --check_out_path=$TMPDIR/check.json \
              --logpath=$TMPDIR/luals-log || true

            if [ -f $TMPDIR/check.json ]; then
              python3 -B ${scripts}/check_meta.py $TMPDIR/check.json ${meta}
            fi

            touch $out
          '';

          default = release;
        });

      checks = forAllSystems (pkgs: {
        inherit (self.packages.${pkgs.system}) meta docs release meta-check;
      });

      # the packages only see files tracked by git, the apps build from the working tree
      apps = forAllSystems (pkgs:
        let
          tools = [ pkgs.python3 pkgs.luajit pkgs.git pkgs.nodejs ];

          app = name: text: {
            type = "app";
            program = pkgs.lib.getExe (pkgs.writeShellApplication { inherit name text; runtimeInputs = tools; });
          };

          # every step owns its folder in <repo>/build and replaces it
          prelude = ''
            root=$(git rev-parse --show-toplevel)
            scripts=$root/.github/scripts
            build=$root/build
            rev=$(git -C "$root" rev-parse --short HEAD 2> /dev/null || echo dev)
            branch=$(git -C "$root" branch --show-current)
            export PYTHONDONTWRITEBYTECODE=1

            build_meta() {
              rm -rf "$build/meta"
              python3 "$scripts/generate_meta.py" --source "$root" --output "$build/meta" \
                --branch "''${branch:-main}" --commit "$rev"
            }

            # the Starlight site of website/, the API pages are generated into it
            build_docs() {
              rm -rf "$build/docs"
              python3 "$scripts/generate_docs.py" --format starlight --input "$build/meta" \
                --output "$root/website/src/content/docs/api" --sidebar "$root/website/src/generated/api-sidebar.json" \
                --repo-url ${repoUrl} --source-ref "$(git -C "$root" rev-parse HEAD 2> /dev/null || echo main)"

              if [ ! -d "$root/website/node_modules" ]; then
                npm --prefix "$root/website" ci
              fi

              npm --prefix "$root/website" run build -- --outDir "$build/docs"
              python3 "$scripts/check_site.py" "$build/docs"
            }

            build_release() {
              rm -rf "$build/release"
              python3 "$scripts/build_release.py" --source "$root" \
                --output "$build/release/dreamwork-$rev.zip" --tree "$build/release/dreamwork" --verify --verbose
            }
          '';
        in
        rec {
          # nix run .#meta -> build/meta
          meta = app "dreamwork-meta" ''
            ${prelude}
            build_meta
          '';

          # nix run .#docs -> build/meta + build/docs
          docs = app "dreamwork-docs" ''
            ${prelude}
            build_meta
            build_docs
          '';

          # nix run .#release -> build/release/dreamwork-<rev>.zip + the stripped files in build/release/dreamwork
          release = app "dreamwork-release" ''
            ${prelude}
            build_release
          '';

          # nix run -> all of the above
          all = app "dreamwork-build" ''
            ${prelude}
            build_meta
            build_docs
            build_release
          '';

          default = all;
        });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [ pkgs.python3 pkgs.luajit pkgs.lua-language-server ];
        };
      });
    };
}
