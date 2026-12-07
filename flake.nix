{
  description = "Canvix — free & open-source graphic design tool";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      # docs/meta edits must not rebuild the app
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.difference ./. (
          lib.fileset.unions [
            ./flake.nix
            ./flake.lock
            ./nix
            ./README.md
            ./CHANGELOG.md
            ./docs
            ./research
            ./.github
            ./packaging
            ./Dockerfile
            ./docker-compose.yml
            ./docker-compose.prebuilt.yml
            ./docker-entrypoint.sh
            (lib.fileset.fileFilter (f: f.hasExt "md") ./.)
          ]
        );
      };
    in
    {
      packages = forAllSystems (pkgs: rec {
        canvix = pkgs.callPackage ./nix/package.nix { inherit src; };
        db-setup = canvix.dbsetup;
        all-in-one = pkgs.callPackage ./nix/all-in-one.nix { inherit canvix; };
        default = all-in-one;
      });

      apps = forAllSystems (
        pkgs:
        let
          p = self.packages.${pkgs.stdenv.hostPlatform.system};
        in
        {
          default = {
            type = "app";
            program = lib.getExe p.all-in-one;
            meta.description = "Run Canvix with a private PostgreSQL (or DATABASE_URL), migrated and seeded";
          };
          server = {
            type = "app";
            program = lib.getExe p.canvix;
            meta.description = "Run only the Canvix production server (PORT, HOSTNAME, DATABASE_URL from env)";
          };
          db-setup = {
            type = "app";
            program = "${p.db-setup}/bin/canvix-db-setup";
            meta.description = "Apply Canvix database migrations and seed the template library";
          };
        }
      );

      checks = forAllSystems (
        pkgs:
        let
          p = self.packages.${pkgs.stdenv.hostPlatform.system};
        in
        {
          e2e = pkgs.callPackage ./nix/e2e.nix {
            inherit (p) canvix;
            canvix-all-in-one = p.all-in-one;
          };
        }
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          nixos-module = pkgs.testers.runNixOSTest (import ./nix/module-test.nix self);
        }
      );

      nixosModules.default = import ./nix/module.nix self;
      nixosModules.canvix = self.nixosModules.default;

      overlays.default = final: _prev: {
        canvix = self.packages.${final.stdenv.hostPlatform.system}.canvix;
      };

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages =
            with pkgs;
            [
              nodejs_22 # matches .node-version and the Docker image
              bun # `npm start` runs the standalone server with bun
              prisma-engines_6 # setup hook exports PRISMA_*_ENGINE_* (matches prisma 6.19.3)
              postgresql_17 # matches CI's postgres:17
              jq
            ]
            ++ lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.playwright-driver.browsers;
          env = {
            PRISMA_ENGINES_CHECKSUM_IGNORE_MISSING = "1";
            NEXT_TELEMETRY_DISABLED = "1";
          }
          // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
            PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
            PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "1";
          };
          # Playwright looks browsers up by revision directory; link the
          # nixpkgs browsers under the revisions the npm-installed
          # playwright-core expects (run `npm ci` first).
          shellHook = lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
            export PLAYWRIGHT_BROWSERS_PATH="$PWD/.cache/ms-playwright-nix"
            if [ -f node_modules/playwright-core/browsers.json ]; then
              rm -rf "$PLAYWRIGHT_BROWSERS_PATH" && mkdir -p "$PLAYWRIGHT_BROWSERS_PATH"
              for d in ${pkgs.playwright-driver.browsers}/*; do
                name=$(basename "$d"); name=''${name%-*}
                rev=$(jq -r --arg n "''${name//_/-}" \
                  '.browsers[] | select(.name == $n) | .revision' node_modules/playwright-core/browsers.json)
                [ -n "$rev" ] && ln -s "$d" "$PLAYWRIGHT_BROWSERS_PATH/$name-$rev"
              done
            fi
          '';
        };
      });
    };
}
