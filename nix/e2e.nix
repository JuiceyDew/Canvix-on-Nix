{
  runCommand,
  canvix,
  canvix-all-in-one,
  nodejs_22,
  curl,
  jq,
  postgresql_17,
}:

# `nix flake check`: boot the all-in-one stack in the sandbox (private
# PostgreSQL, migrations + seed, server, every feature switch) and probe it
# over loopback.
runCommand "canvix-e2e"
  {
    nativeBuildInputs = [
      canvix-all-in-one
      nodejs_22
      curl
      jq
      postgresql_17
    ];
  }
  ''
    export HOME=$TMPDIR CANVIX_DATA_DIR=$TMPDIR/data PORT=3123
    base=http://127.0.0.1:3123
    fail() { echo "e2e: $*" >&2; cat $TMPDIR/stack.log >&2; exit 1; }

    canvix-all-in-one > $TMPDIR/stack.log 2>&1 &
    pid=$!
    for _ in $(seq 300); do
      curl -sf $base/api/health >/dev/null && break
      kill -0 $pid 2>/dev/null || fail "stack exited before the server came up"
      sleep 1
    done

    # ── health: database, every migration, template library, version ──
    curl -sf "$base/api/health?v=2" | tee $TMPDIR/health.json | jq -e '
      .ok == true and .templates >= 110 and .app.version == "${canvix.version}"
    ' >/dev/null || fail "health: $(cat $TMPDIR/health.json)"
    applied=$(psql -h 127.0.0.1 -p 55432 -U canvix -d canvix -tAc \
      'SELECT count(*) FROM _prisma_migrations WHERE finished_at IS NOT NULL')
    expected=$(ls -d ${canvix.dbsetup}/share/canvix/prisma/migrations/*/ | wc -l)
    [ "$applied" = "$expected" ] || fail "migrations: $applied of $expected applied"

    # ── first-run files ──
    [ -s $CANVIX_DATA_DIR/canvix.env ] || fail "canvix.env not created"
    [ -s $CANVIX_DATA_DIR/mcp-token ] || fail "mcp-token not created"
    token=$(cat $CANVIX_DATA_DIR/mcp-token)

    # ── pages and static assets ──
    code() { curl -s -o /dev/null -w '%{http_code}' "$base$1"; }
    for p in / /sitemap.xml /api/templates /canvix.svg /robots.txt; do
      [ "$(code $p)" = 200 ] || fail "$p not 200 ($(code $p))"
    done
    chunk=$(curl -s $base/ | grep -o '/_next/static/[^"]*\.js' | head -1)
    [ -n "$chunk" ] && [ "$(code "$chunk")" = 200 ] || fail ".next/static not served"
    sfx=$(cd ${canvix}/share/canvix/public && find sfx -type f | head -1)
    [ "$(code "/$sfx")" = 200 ] || fail "sound pack /$sfx not served"
    plug=$(cd ${canvix}/share/canvix/public && find plugins -type f | head -1)
    [ "$(code "/$plug")" = 200 ] || fail "bundled plugin /$plug not served"

    # ── plugins enabled (503 means the CANVIX_PLUGINS gate is closed) ──
    c=$(code /api/plugins)
    [ "$c" != 503 ] && [ "$c" != 404 ] || fail "/api/plugins disabled ($c)"

    # ── stock media availability endpoints answer (keys are optional) ──
    for p in /api/stock-photo/available /api/stock-video/available /api/stock-sound/available; do
      [ "$(code $p)" = 200 ] || fail "$p not 200"
    done

    # ── MCP with the generated token: create, draw, rasterize with sharp ──
    mcp() {
      curl -sf $base/api/mcp -H "Authorization: Bearer $token" \
        -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
        -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"$1\",\"params\":$2}"
    }
    [ "$(code /api/mcp -X POST)" != 200 ] || fail "MCP answered without a token"
    mcp tools/list '{}' | jq -e '.result.tools | map(.name) | index("export_design")' >/dev/null \
      || fail "MCP tools/list"
    id=$(mcp tools/call '{"name":"create_design","arguments":{"name":"e2e","width":400,"height":300}}' \
      | tee $TMPDIR/create.json | jq -r '.result.content[0].text' | grep -oE '"(design_)?id": *"[^"]+"' | head -1 | grep -oE '"[^"]+"$' | tr -d '"')
    [ -n "$id" ] || fail "MCP create_design: $(cat $TMPDIR/create.json)"
    mcp tools/call "{\"name\":\"add_text\",\"arguments\":{\"design_id\":\"$id\",\"text\":\"Hello Nix\"}}" \
      | jq -e '.result.isError == false' >/dev/null || fail "MCP add_text"
    mcp tools/call "{\"name\":\"export_design\",\"arguments\":{\"design_id\":\"$id\",\"format\":\"png\"}}" \
      | tee $TMPDIR/png.json | jq -e '.result.content[0].type == "image" and (.result.content[0].data | length) > 100' \
      >/dev/null || fail "MCP PNG export: $(head -c 600 $TMPDIR/png.json)"

    ! grep -qE 'EROFS|Failed to write|template_library_sync_failed' $TMPDIR/stack.log \
      || fail "errors in log"

    kill -TERM $pid
    wait $pid || true
    [ ! -e $CANVIX_DATA_DIR/postgres/postmaster.pid ] || fail "PostgreSQL left running"

    echo "e2e: all probes passed"
    touch $out
  ''
