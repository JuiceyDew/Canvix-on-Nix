{
  writeShellApplication,
  canvix,
  postgresql_17,
  coreutils,
  gnugrep,
}:

# `nix run`: one command from nothing to a running Canvix with every
# feature switched on.
#
# - Without DATABASE_URL a private PostgreSQL lives in $CANVIX_DATA_DIR
#   (default ~/.local/share/canvix), listens on 127.0.0.1:$CANVIX_PG_PORT
#   only, and stops when the server does.
# - $CANVIX_DATA_DIR/canvix.env holds API keys and settings (created on the
#   first run from canvix.env.example); the shell environment wins over it.
# - Plugins are on, and an MCP token is generated once and kept in
#   $CANVIX_DATA_DIR/mcp-token.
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
    data="''${CANVIX_DATA_DIR:-''${XDG_DATA_HOME:-$HOME/.local/share}/canvix}"
    mkdir -p "$data"
    umask 077

    # ── settings file: the shell environment takes precedence ──────────
    envfile="$data/canvix.env"
    if [ ! -e "$envfile" ]; then
      install -m 600 ${./canvix.env.example} "$envfile"
      echo "canvix: created $envfile — put API keys there to enable AI and stock media"
    fi
    shellenv="$(export -p)"
    set -a
    # shellcheck disable=SC1090
    . "$envfile"
    set +a
    eval "$shellenv"

    # ── feature defaults ────────────────────────────────────────────────
    export CANVIX_PLUGINS="''${CANVIX_PLUGINS:-1}"
    if [ -z "''${CANVIX_MCP_TOKEN:-}" ]; then
      if [ ! -s "$data/mcp-token" ]; then
        od -An -N24 -tx1 /dev/urandom | tr -d ' \n' > "$data/mcp-token"
      fi
      CANVIX_MCP_TOKEN="$(cat "$data/mcp-token")"
    fi
    export CANVIX_MCP_TOKEN
    export PORT="''${PORT:-3000}"
    # HOSTNAME is often inherited from the login shell (the machine name),
    # which the Next server would try to bind, so it is set explicitly.
    HOSTNAME="''${CANVIX_HOST:-127.0.0.1}"
    export HOSTNAME

    # ── database ────────────────────────────────────────────────────────
    if [ -z "''${DATABASE_URL:-}" ]; then
      pgdata="$data/postgres"
      pgport="''${CANVIX_PG_PORT:-55432}"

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

    # ── banner ──────────────────────────────────────────────────────────
    host="$HOSTNAME"
    if [ "$host" = 0.0.0.0 ]; then host=localhost; fi
    url="http://$host:$PORT"
    on() { if [ -n "$1" ]; then echo on; else echo "off ($2)"; fi; }
    ai="''${ZAI_API_KEY:-}"
    for f in ./.z-ai-config "$HOME/.z-ai-config" /etc/.z-ai-config; do
      if [ -e "$f" ]; then ai=1; fi
    done
    plugins=off
    case "$CANVIX_PLUGINS" in 1 | true | on) plugins=on ;; esac
    cat <<EOF

    ── Canvix ${canvix.version} ─────────────────────────────────────
      open       $url
      data       $data
      settings   $envfile
      MCP        POST $url/api/mcp
                 Authorization: Bearer $CANVIX_MCP_TOKEN
      plugins    $plugins
      AI         $(on "$ai" "set ZAI_BASE_URL/ZAI_API_KEY, or add a key in Profile → AI providers")
      stock      $(on "''${PEXELS_API_KEY:-}''${PIXABAY_API_KEY:-}" "set PEXELS_API_KEY or PIXABAY_API_KEY")
      sound      $(on "''${FREESOUND_API_KEY:-}" "set FREESOUND_API_KEY; the built-in sound pack works anyway")
    ─────────────────────────────────────────────────────────────────

    EOF

    canvix &
    server=$!
    trap 'kill "$server" 2>/dev/null' INT TERM
    wait "$server" || true
    wait "$server" 2>/dev/null || true
  '';
}
