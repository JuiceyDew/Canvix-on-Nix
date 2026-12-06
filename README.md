<div align="center">

<img src="public/canvix.svg" width="72" alt="Canvix logo" />
&nbsp;&nbsp;
<img src="https://raw.githubusercontent.com/NixOS/nixos-artwork/master/logo/nix-snowflake-colours.svg" width="72" alt="Nix logo" />

# Canvix on Nix

A Nix flake for [Canvix](https://github.com/mir-ashiq/canvix), the free and open-source graphic design tool.

For features, configuration and everything else, see the **[official Canvix repository](https://github.com/mir-ashiq/canvix)**.

</div>

## Requirements

[Nix](https://nixos.org/download) with flakes enabled (`experimental-features = nix-command flakes`). Nothing else: PostgreSQL is included.

## Usage

```bash
nix run github:JuiceyDew/Canvix-on-Nix
```

Open <http://localhost:3000>. That one command:

1. creates a private PostgreSQL in `~/.local/share/canvix` (first run only) and starts it on `127.0.0.1:55432`,
2. applies migrations and seeds the 110 templates (repeat runs only apply what's pending),
3. starts the Canvix server, and
4. stops PostgreSQL again when you press Ctrl-C.

Your designs persist in that data directory across runs.

### Use your own database

Set `DATABASE_URL` and no local PostgreSQL is started:

```bash
DATABASE_URL=postgresql://user:pass@host:5432/canvix nix run github:JuiceyDew/Canvix-on-Nix
```

## Environment

| Variable | Default | Purpose |
|---|---|---|
| `DATABASE_URL` | private local PostgreSQL | Use an existing database instead |
| `PORT` | `3000` | Server port |
| `HOSTNAME` | `0.0.0.0` | Server bind address (`127.0.0.1` for local only) |
| `CANVIX_DATA_DIR` | `~/.local/share/canvix` | Where the private PostgreSQL keeps its data |
| `CANVIX_PG_PORT` | `55432` | Port of the private PostgreSQL |

Other app settings (AI providers, MCP token, rate limits, …) are documented in the [official repository](https://github.com/mir-ashiq/canvix).

## Outputs

| Output | Description |
|---|---|
| `packages.default` / `apps.default` | All-in-one launcher (above) |
| `packages.canvix` / `apps.server` | Server only; needs `DATABASE_URL` |
| `packages.db-setup` / `apps.db-setup` | Migrations + template seed only; needs `DATABASE_URL` |
| `checks.e2e` | Boots the full stack in the build sandbox and probes it |
| `devShells.default` | Node.js, Bun, Prisma engines, PostgreSQL 17 |

Supported systems: `x86_64-linux`, `aarch64-linux`, `aarch64-darwin`.

## Build, test, develop

```bash
nix build          # all-in-one launcher → ./result/bin/canvix-all-in-one
nix flake check    # end-to-end test: database, migrations, seed, server, assets
nix develop        # dev shell
```

## License

MIT, same as [Canvix](https://github.com/mir-ashiq/canvix).
