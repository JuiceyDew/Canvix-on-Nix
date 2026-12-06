<div align="center">

<img src="public/canvix.svg" width="72" alt="Canvix logo" />
&nbsp;&nbsp;
<img src="https://raw.githubusercontent.com/NixOS/nixos-artwork/master/logo/nix-snowflake-colours.svg" width="72" alt="Nix logo" />

# Canvix on Nix

A Nix flake for [Canvix](https://github.com/mir-ashiq/canvix), the free and open-source graphic design tool.

For features, configuration and everything else, see the **[official Canvix repository](https://github.com/mir-ashiq/canvix)**.

</div>

## Requirements

- [Nix](https://nixos.org/download) with flakes enabled (`experimental-features = nix-command flakes`)
- A PostgreSQL database

## Usage

```bash
# 1. Apply migrations and seed the template library
DATABASE_URL=postgresql://user:pass@host:5432/canvix \
  nix run github:JuiceyDew/Canvix-on-Nix#db-setup

# 2. Start the server (default: 0.0.0.0:3000)
DATABASE_URL=postgresql://user:pass@host:5432/canvix PORT=3000 \
  nix run github:JuiceyDew/Canvix-on-Nix
```

`db-setup` is safe to run again; it only applies pending migrations.

## Outputs

| Output | Description |
|---|---|
| `packages.canvix` (`default`) | Production Next.js server: `bin/canvix` |
| `packages.db-setup` | `bin/canvix-db-setup`: Prisma migrations + template seed |
| `apps.default`, `apps.db-setup` | `nix run` entry points for the above |
| `devShells.default` | Node.js, Bun, Prisma engines, PostgreSQL 17 |

Supported systems: `x86_64-linux`, `aarch64-linux`, `aarch64-darwin`.

## Environment

| Variable | Used by | Default |
|---|---|---|
| `DATABASE_URL` | both | required |
| `PORT` | server | `3000` |
| `HOSTNAME` | server | `0.0.0.0` |

Other app settings (auth, storage, etc.) are documented in the [official repository](https://github.com/mir-ashiq/canvix).

## Build or develop locally

```bash
nix build              # server  → ./result/bin/canvix
nix build .#db-setup   # setup   → ./result-dbsetup/bin/canvix-db-setup
nix develop            # dev shell
```

## License

MIT, same as [Canvix](https://github.com/mir-ashiq/canvix).
