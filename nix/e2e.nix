{
  runCommand,
  canvix,
  canvix-all-in-one,
  nodejs,
  curl,
  jq,
}:

# `nix flake check`: boot the all-in-one stack in the sandbox (private
# PostgreSQL, migrations + seed, server) and probe it over loopback.
runCommand "canvix-e2e"
  {
    nativeBuildInputs = [
      canvix-all-in-one
      nodejs
      curl
      jq
    ];
  }
  ''
    export HOME=$TMPDIR CANVIX_DATA_DIR=$TMPDIR/data PORT=3123 HOSTNAME=127.0.0.1
    base=http://127.0.0.1:3123
    fail() { echo "e2e: $*" >&2; cat $TMPDIR/stack.log >&2; exit 1; }

    canvix-all-in-one > $TMPDIR/stack.log 2>&1 &
    pid=$!
    for _ in $(seq 180); do
      curl -sf $base/api/health >/dev/null && break
      kill -0 $pid 2>/dev/null || fail "stack exited before the server came up"
      sleep 1
    done

    curl -sf "$base/api/health?v=2" | tee $TMPDIR/health.json | jq -e '
      .ok == true and .templates == 110 and .app.version == "${canvix.version}"
    ' >/dev/null || fail "health: $(cat $TMPDIR/health.json)"

    code() { curl -s -o /dev/null -w '%{http_code}' "$base$1"; }
    [ "$(code /)" = 200 ] || fail "/ not 200"
    [ "$(code /canvix.svg)" = 200 ] || fail "public/ not served"
    chunk=$(curl -s $base/ | grep -o '/_next/static/[^"]*\.js' | head -1)
    [ -n "$chunk" ] && [ "$(code "$chunk")" = 200 ] || fail ".next/static not served"
    [ "$(code /api/templates)" = 200 ] || fail "/api/templates not 200"

    node -e "
      require('${canvix}/share/canvix/node_modules/sharp')({ create: { width: 2, height: 2, channels: 3, background: '#000' } })
        .png().toBuffer().then(b => { if (!b.length) process.exit(1) })
    " || fail "sharp cannot render PNG"

    ! grep -qE 'EROFS|Failed to write' $TMPDIR/stack.log || fail "write errors in log"

    kill -TERM $pid
    wait $pid || true
    [ ! -e $CANVIX_DATA_DIR/postgres/postmaster.pid ] || fail "PostgreSQL left running"

    echo "e2e: all probes passed"
    touch $out
  ''
