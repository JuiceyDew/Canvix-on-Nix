self:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.canvix;
  inherit (lib)
    mkEnableOption
    mkOption
    mkIf
    types
    optional
    ;
  localDb = cfg.database.createLocally;
in
{
  options.services.canvix = {
    enable = mkEnableOption "Canvix, the open-source graphic design tool";

    package = mkOption {
      type = types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.canvix;
      defaultText = lib.literalExpression "canvix-on-nix.packages.\${system}.canvix";
      description = "The Canvix package to run.";
    };

    host = mkOption {
      type = types.str;
      default = "127.0.0.1";
      description = "Address the server binds to. Use 0.0.0.0 to listen on every interface.";
    };

    port = mkOption {
      type = types.port;
      default = 3000;
      description = "Port the server listens on.";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = false;
      description = "Open {option}`services.canvix.port` in the firewall.";
    };

    database = {
      createLocally = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Create a local PostgreSQL database and user named `canvix`,
          reached over the Unix socket with peer authentication.
        '';
      };
      url = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "postgresql://canvix@db.example.org:5432/canvix";
        description = ''
          Connection string for an external database. Leave null with
          {option}`database.createLocally`. Put a URL containing a password
          in {option}`environmentFile` as `DATABASE_URL=…` instead.
        '';
      };
    };

    plugins.enable = mkOption {
      type = types.bool;
      default = true;
      description = "Enable the plugin system (sets `CANVIX_PLUGINS=1`).";
    };

    mcpTokenFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = ''
        File holding the bearer token for the MCP endpoint (`POST /api/mcp`).
        When null, a token is generated on first start and kept in
        `/var/lib/canvix/mcp-token`.
      '';
    };

    environment = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = {
        CANVIX_ADMIN_USERS = "alice";
        ZAI_BASE_URL = "https://api.openai.com/v1";
        SITE_URL = "https://canvix.example.org";
      };
      description = "Extra environment variables. See upstream `.env.example` for every setting.";
    };

    environmentFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      example = "/run/secrets/canvix.env";
      description = ''
        An env file for secrets, for example `ZAI_API_KEY=…`, `PEXELS_API_KEY=…`,
        `PIXABAY_API_KEY=…`, `FREESOUND_API_KEY=…` or `DATABASE_URL=…`.
      '';
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = localDb || cfg.database.url != null || cfg.environmentFile != null;
        message = "services.canvix: set database.url (or DATABASE_URL in environmentFile) when database.createLocally is false.";
      }
    ];

    services.postgresql = mkIf localDb {
      enable = true;
      ensureDatabases = [ "canvix" ];
      ensureUsers = [
        {
          name = "canvix";
          ensureDBOwnership = true;
        }
      ];
    };

    users.users.canvix = {
      isSystemUser = true;
      group = "canvix";
      home = "/var/lib/canvix";
    };
    users.groups.canvix = { };

    networking.firewall.allowedTCPPorts = optional cfg.openFirewall cfg.port;

    systemd.services.canvix = {
      description = "Canvix graphic design tool";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ] ++ optional localDb "postgresql.target";
      wants = [ "network-online.target" ];
      requires = optional localDb "postgresql.target";

      environment = {
        HOSTNAME = cfg.host;
        PORT = toString cfg.port;
        HOME = "/var/lib/canvix";
        CANVIX_PLUGINS = if cfg.plugins.enable then "1" else "0";
      }
      // lib.optionalAttrs localDb {
        DATABASE_URL = "postgresql://canvix@localhost/canvix?host=/run/postgresql";
      }
      // lib.optionalAttrs (cfg.database.url != null) { DATABASE_URL = cfg.database.url; }
      // cfg.environment;

      path = [ pkgs.coreutils ];

      # migrations + template library, then the server
      preStart = ''
        ${cfg.package.dbsetup}/bin/canvix-db-setup
      '';
      script = ''
        ${
          if cfg.mcpTokenFile != null then
            ''CANVIX_MCP_TOKEN="$(cat ${lib.escapeShellArg cfg.mcpTokenFile})"''
          else
            ''
              if [ -z "''${CANVIX_MCP_TOKEN:-}" ]; then
                [ -s "$STATE_DIRECTORY/mcp-token" ] \
                  || (umask 077; od -An -N24 -tx1 /dev/urandom | tr -d ' \n' > "$STATE_DIRECTORY/mcp-token")
                CANVIX_MCP_TOKEN="$(cat "$STATE_DIRECTORY/mcp-token")"
              fi
            ''
        }
        export CANVIX_MCP_TOKEN
        exec ${lib.getExe cfg.package}
      '';

      serviceConfig = {
        User = "canvix";
        Group = "canvix";
        StateDirectory = "canvix";
        StateDirectoryMode = "0700";
        WorkingDirectory = "/var/lib/canvix";
        EnvironmentFile = optional (cfg.environmentFile != null) cfg.environmentFile;
        Restart = "on-failure";
        RestartSec = 5;
        # migrations + seeding a fresh database take a while on slow disks
        TimeoutStartSec = "10min";

        NoNewPrivileges = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        CapabilityBoundingSet = "";
        SystemCallArchitectures = "native";
        UMask = "0077";
      };
    };
  };
}
