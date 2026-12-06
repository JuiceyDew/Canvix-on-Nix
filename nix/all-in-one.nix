{
  writeShellApplication,
  canvix,
  postgresql_17,
  coreutils,
  gnugrep,
}:

# `nix run`: one command from nothing to a running Canvix.
# Without DATABASE_URL a private PostgreSQL lives in $CANVIX_DATA_DIR
# (default ~/.local/share/canvix), listens on 127.0.0.1:$CANVIX_PG_PORT
# only, and stops when the server does.
writeShellApplication {
  name = "canvix-all-in-one";
  runtimeInputs = [
    canvix
    canvix.dbsetup
    postgresql_17
    coreutils
    gnugrep
  ];
  text = ''
    if [ -z "''${DATABASE_URL:-}" ]; then
      data="''${CANVIX_DATA_DIR:-''${XDG_DATA_HOME:-$HOME/.local/share}/canvix}"
      pgdata="$data/postgres"
      pgport="''${CANVIX_PG_PORT:-55432}"
      mkdir -p "$data"

      if [ ! -s "$pgdata/PG_VERSION" ]; then
        echo "canvix: creating database cluster in $pgdata"
        initdb -D "$pgdata" -U canvix --auth=trust --encoding=UTF8 --no-locale >/dev/null
      fi

      if pg_ctl -D "$pgdata" status >/dev/null 2>&1; then
        echo "canvix: PostgreSQL already running for $pgdata — reusing it"
      else
        pg_ctl -D "$pgdata" -l "$data/postgres.log" -w \
          -o "-p $pgport -h 127.0.0.1 -c unix_socket_directories=''\'''\'" start >/dev/null \
          || { echo "canvix: PostgreSQL failed to start, see $data/postgres.log" >&2; exit 1; }
        trap 'pg_ctl -D "$pgdata" -m fast stop >/dev/null' EXIT
      fi

      if ! psql -h 127.0.0.1 -p "$pgport" -U canvix -d postgres -tAc \
        "SELECT 1 FROM pg_database WHERE datname = 'canvix'" | grep -q 1; then
        createdb -h 127.0.0.1 -p "$pgport" -U canvix canvix
      fi
      export DATABASE_URL="postgresql://canvix@127.0.0.1:$pgport/canvix"
    fi

    canvix-db-setup

    canvix &
    server=$!
    trap 'kill "$server" 2>/dev/null' INT TERM
    wait "$server" || true
    wait "$server" 2>/dev/null || true
  '';
}
