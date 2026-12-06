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
        default = canvix;
        db-setup = canvix.dbsetup;
      });

      apps = forAllSystems (
        pkgs:
        let
          p = self.packages.${pkgs.stdenv.hostPlatform.system};
        in
        {
          default = {
            type = "app";
            program = lib.getExe p.canvix;
            meta.description = "Run the Canvix production server (PORT, HOSTNAME, DATABASE_URL from env)";
          };
          db-setup = {
            type = "app";
            program = "${p.db-setup}/bin/canvix-db-setup";
            meta.description = "Apply Canvix database migrations and seed the template library";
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
