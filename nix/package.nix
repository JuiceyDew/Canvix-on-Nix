{
  lib,
  buildNpmPackage,
  importNpmLock,
  nodejs_22,
  bash,
  coreutils,
  gnugrep,
  makeWrapper,
  prisma-engines_6,
  makeFontsConf,
  dejavu_fonts,
  liberation_ttf,
  noto-fonts-color-emoji,
  src,
}:

let
  packageJson = lib.importJSON ../package.json;
  # server-side PNG export (sharp → libvips → fontconfig) needs fonts that
  # exist on every host, NixOS and the build sandbox included
  fontsConf = makeFontsConf {
    fontDirectories = [
      dejavu_fonts
      liberation_ttf
      noto-fonts-color-emoji
    ];
  };
in
buildNpmPackage {
  pname = "canvix";
  inherit (packageJson) version;
  inherit src;
  nodejs = nodejs_22;

  # out:     standalone Next server (small closure)
  # dbsetup: source + full node_modules + generated client, for
  #          migrations and the template seed (large closure, only
  #          realised when db-setup is used)
  outputs = [
    "out"
    "dbsetup"
  ];

  # Hash-free: every tarball is pinned by its package-lock integrity.
  npmDeps = importNpmLock {
    package = packageJson;
    packageLock = lib.importJSON ../package-lock.json;
  };
  npmConfigHook = importNpmLock.npmConfigHook;
  # Dependency install scripts either download binaries (@prisma/engines)
  # or execute prebuilt ones (workerd); neither works in the sandbox and
  # none is needed — the Prisma client is generated in preBuild.
  npmRebuildFlags = [ "--ignore-scripts" ];

  nativeBuildInputs = [
    makeWrapper
    prisma-engines_6 # setup hook exports PRISMA_*_ENGINE_* paths
  ];

  env = {
    NEXT_TELEMETRY_DISABLED = "1";
    CHECKPOINT_DISABLE = "1";
    PRISMA_ENGINES_CHECKSUM_IGNORE_MISSING = "1";
    PRISMA_HIDE_UPDATE_MESSAGE = "1";
  };

  # prisma generate + the workerd-safe wasm patch (package.json "db:generate")
  preBuild = ''
    npm run db:generate
  '';
  # buildPhase: `npm run build` → scripts/build.mjs → next build + standalone copy

  installPhase = ''
    runHook preInstall

    mkdir -p $out/share/canvix $out/bin
    cp -a .next/standalone/. $out/share/canvix/
    # sharp loads its platform build (@img/sharp-<os>-<arch>, libvips)
    # through a computed require; Next's trace keeps only their
    # package.json files, so PNG export in /api/mcp would fail
    cp -a node_modules/@img/sharp-* $out/share/canvix/node_modules/@img/
    makeWrapper ${lib.getExe nodejs_22} $out/bin/canvix \
      --add-flags $out/share/canvix/server.js \
      --set NODE_ENV production \
      --set npm_package_version ${packageJson.version} \
      --set-default FONTCONFIG_FILE ${fontsConf} \
      --set-default NEXT_TELEMETRY_DISABLED 1

    # .package-lock.json records file:/nix/store/…tgz paths — would drag
    # every npm tarball into the closure
    rm -f node_modules/.package-lock.json
    rm -rf node_modules/.cache
    mkdir -p $dbsetup/share/canvix/scripts $dbsetup/bin
    cp -a package.json tsconfig.json prisma src node_modules $dbsetup/share/canvix/
    cp scripts/db-setup.sh $dbsetup/share/canvix/scripts/
    makeWrapper ${lib.getExe bash} $dbsetup/bin/canvix-db-setup \
      --add-flags $dbsetup/share/canvix/scripts/db-setup.sh \
      --prefix PATH : ${
        lib.makeBinPath [
          nodejs_22
          coreutils
          gnugrep
          bash # npx runs package bins through sh
        ]
      } \
      --set CANVIX_SKIP_GENERATE 1 \
      --set PRISMA_SCHEMA_ENGINE_BINARY ${prisma-engines_6}/bin/schema-engine \
      --set PRISMA_QUERY_ENGINE_BINARY ${prisma-engines_6}/bin/query-engine \
      --set PRISMA_QUERY_ENGINE_LIBRARY ${lib.getLib prisma-engines_6}/lib/libquery_engine.node \
      --set PRISMA_FMT_BINARY ${prisma-engines_6}/bin/prisma-fmt \
      --set PRISMA_ENGINES_CHECKSUM_IGNORE_MISSING 1 \
      --set PRISMA_HIDE_UPDATE_MESSAGE 1 \
      --set CHECKPOINT_DISABLE 1 \
      --set npm_config_offline true \
      --set npm_config_update_notifier false

    runHook postInstall
  '';

  # prebuilt npm binaries (.node addons, esbuild, workerd) ship as-is
  dontStrip = true;
  dontPatchELF = true;

  meta = {
    inherit (packageJson) description;
    homepage = "https://github.com/mir-ashiq/canvix";
    license = lib.licenses.mit;
    mainProgram = "canvix";
    platforms = lib.platforms.linux ++ lib.platforms.darwin;
  };
}
