<div align="center">

<img src="public/canvix.svg" width="72" alt="Canvix logo" />
&nbsp;&nbsp;
<img src="https://raw.githubusercontent.com/NixOS/nixos-artwork/master/logo/nix-snowflake-colours.svg" width="72" alt="Nix logo" />

# Canvix on Nix

A Nix flake for [Canvix](https://github.com/mir-ashiq/canvix), the free and open-source graphic design tool.

Tracks upstream **v0.35.1** (`package.json` version 0.31.0). For features and app documentation, see the **[official Canvix repository](https://github.com/mir-ashiq/canvix)**; its docs are also in [`docs/`](docs).

</div>

## Requirements

[Nix](https://nixos.org/download) with flakes enabled (`experimental-features = nix-command flakes`). Nothing else: PostgreSQL, fonts and every native dependency are included.

If flakes aren't enabled, add `--extra-experimental-features 'nix-command flakes'` to the commands below.

## Usage

```bash
nix run github:JuiceyDew/Canvix-on-Nix
```

Open <http://localhost:3000>. That one command:

1. creates a private PostgreSQL in `~/.local/share/canvix` (first run only) and starts it on `127.0.0.1:55432`,
2. applies all migrations and loads the template library (repeat runs only apply what's pending),
3. turns on every feature that needs no account: plugins, and the MCP endpoint with a generated token,
4. starts the Canvix server and prints what's enabled, and
5. stops PostgreSQL again when you press Ctrl-C.

Your designs persist in that data directory across runs.

### Enabling AI and stock media

Some features call outside services and need your own API key. On the first run, a settings file is created at `~/.local/share/canvix/canvix.env`. Uncomment the keys you have and restart:

| Feature | Setting | Without it |
|---|---|---|
| AI: Magic Layers, Assistant, Magic Write, image generation and editing, translate, design agent | `ZAI_BASE_URL`, `ZAI_API_KEY` (any OpenAI-compatible API), optional `ZAI_*_MODEL` pins | Each user can still add their own key in the app under **Profile → AI providers** |
| Stock photos and videos | `PEXELS_API_KEY` and/or `PIXABAY_API_KEY` (free) | The built-in photo set still works |
| Stock sound search | `FREESOUND_API_KEY` (free) | The built-in sound pack, voiceover recording and uploads still work |
| Admin console | `CANVIX_ADMIN_USERS=alice,bob` | No admin users |
| Site fonts in the font list and PDF export | `CANVIX_CUSTOM_FONTS=/path/to/dir` | Google Fonts and the built-in fonts |

Exported variables in your shell override the file. The file lists every other setting too: rate limits, logging, upload quotas.

Everything else works out of the box, with nothing to configure: the editor, templates, uploads, folders, comments, version history, real-time collaboration, plugins (Word Cloud included), PNG, PDF, SVG, PPTX, GIF and video export, background removal (its model downloads from img.ly in the browser), and the REST and MCP APIs.

### MCP (AI agents)

The MCP endpoint is `POST http://localhost:3000/api/mcp`. The startup banner prints the token, which is kept in `~/.local/share/canvix/mcp-token`. Users can also create personal API keys in the app.

### Use your own database

Set `DATABASE_URL` and no local PostgreSQL is started:

```bash
DATABASE_URL=postgresql://user:pass@host:5432/canvix nix run github:JuiceyDew/Canvix-on-Nix
```

### Launcher settings

| Variable | Default | Purpose |
|---|---|---|
| `DATABASE_URL` | private local PostgreSQL | Use an existing database instead |
| `PORT` | `3000` | Server port |
| `CANVIX_HOST` | `127.0.0.1` | Bind address (`0.0.0.0` to allow other machines) |
| `CANVIX_DATA_DIR` | `~/.local/share/canvix` | Database, `canvix.env`, `mcp-token` |
| `CANVIX_PG_PORT` | `55432` | Port of the private PostgreSQL |
| `CANVIX_PLUGINS` | `1` | `0` turns plugins off |
| `CANVIX_MCP_TOKEN` | generated | Override the MCP token |

## NixOS

```nix
{
  inputs.canvix.url = "github:JuiceyDew/Canvix-on-Nix";

  outputs = { nixpkgs, canvix, ... }: {
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      modules = [
        canvix.nixosModules.default
        {
          services.canvix = {
            enable = true;
            host = "0.0.0.0";          # default 127.0.0.1 (put a reverse proxy in front)
            port = 3000;
            openFirewall = true;
            environment = {
              CANVIX_ADMIN_USERS = "alice";
              SITE_URL = "https://canvix.example.org";
            };
            # ZAI_API_KEY=…, PEXELS_API_KEY=…, FREESOUND_API_KEY=… (keep secrets out of the store)
            environmentFile = "/run/secrets/canvix.env";
          };
        }
      ];
    };
  };
}
```

By default the module creates a local PostgreSQL database and connects to it over the Unix socket. Migrations and the template library are applied on every start. Plugins are on, and an MCP token is generated in `/var/lib/canvix/mcp-token`.

| Option | Default | |
|---|---|---|
| `database.createLocally` | `true` | Set `false` and give `database.url` (or `DATABASE_URL` in `environmentFile`) to use an external database |
| `plugins.enable` | `true` | |
| `mcpTokenFile` | generated | File holding the MCP token |
| `package` | this flake's `canvix` | |

An overlay, `overlays.default`, adds `pkgs.canvix`.

## Outputs

| Output | Description |
|---|---|
| `packages.default` / `apps.default` | All-in-one launcher (above) |
| `packages.canvix` / `apps.server` | Server only; needs `DATABASE_URL` |
| `packages.db-setup` / `apps.db-setup` | Migrations and template library only; needs `DATABASE_URL` |
| `nixosModules.default` | `services.canvix` |
| `overlays.default` | `pkgs.canvix` |
| `checks.e2e` | Boots the full stack in the build sandbox and probes it: health, all migrations, pages, assets, plugins, MCP, PNG rendering |
| `checks.nixos-module` | NixOS VM test of the module (Linux) |
| `devShells.default` | Node.js 22, Bun, Prisma engines, PostgreSQL 17, Playwright browsers (Linux) |
| `formatter` | `nix fmt` |

Supported systems: `x86_64-linux`, `aarch64-linux`, `aarch64-darwin`.

## Build, test, develop

```bash
nix build          # all-in-one launcher → ./result/bin/canvix-all-in-one
nix flake check    # end-to-end test + NixOS VM test
nix develop        # dev shell; then: npm ci && npm run dev
```

The dev shell maps the nixpkgs Playwright browsers onto the Playwright version installed by `npm ci`, so `npm run test:ui` works on NixOS.

## Updating to a new upstream release

This repository is upstream Canvix plus the `nix/` directory, `flake.nix`, `flake.lock`, this README and one small patch to `scripts/db-setup.sh` (`CANVIX_SKIP_GENERATE`).

```bash
git remote add upstream https://github.com/mir-ashiq/canvix   # once
git fetch upstream && git merge upstream/main
nix flake check
```

Merge conflicts should only touch `README.md`, `.gitignore` or `scripts/db-setup.sh`. Keep this README and the Nix lines in the other two.

## License

MIT, same as [Canvix](https://github.com/mir-ashiq/canvix).
