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
      );

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            nodejs
            bun # `npm start` runs the standalone server with bun
            prisma-engines_6 # setup hook exports PRISMA_*_ENGINE_* (matches prisma 6.19.3)
            postgresql_17 # matches CI's postgres:17
          ];
          env.PRISMA_ENGINES_CHECKSUM_IGNORE_MISSING = "1";
        };
      });
    };
}
