# The site's backend: member accounts, stored in Postgres. It listens on
# localhost only. Caddy passes /trpc/, /calendar/, /rss/, and /a/ to it and
# serves everything else itself.
{
  config,
  lib,
  pkgs,
  site,
  ...
}:
let
  inherit (config.redwood) domain;
  port = "3000";
  # The address people type. The VM test's domain already has its http://.
  origin = if lib.hasInfix "://" domain then domain else "https://${domain}";
  # No host in the URL means the unix socket.
  databaseUrl = "postgresql:///redwood";
  main = "${lib.getExe pkgs.nodejs_24} ${site.server}/src/main.cjs";
in
{
  systemd.services.redwood-backend = {
    description = "Redwood Society backend";
    wantedBy = [ "multi-user.target" ];
    # wants, not requires: if Postgres or Valhalla is late or restarts, keep retrying.
    wants = [
      "postgresql.target"
      "valhalla.service"
    ];
    after = [
      "postgresql.target"
      "valhalla.service"
    ];
    environment = {
      DATABASE_URL = databaseUrl;
      ORIGIN = origin;
      PORT = port;
      NODE_ENV = "production";
      VALHALLA_URL = "http://127.0.0.1:8002";
    };
    serviceConfig = {
      User = "redwood";
      Group = "redwood";
      ExecStartPre = "${main} migrate";
      ExecStart = "${main} serve";
      Restart = "always";
      RestartSec = 5;

      # It needs the Postgres socket and localhost, and nothing else.
      # MemoryDenyWriteExecute is absent because Node compiles code at run time.
      IPAddressAllow = "localhost";
      IPAddressDeny = "any";
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_INET"
      ];
      CapabilityBoundingSet = "";
      LockPersonality = true;
      NoNewPrivileges = true;
      PrivateDevices = true;
      PrivateTmp = true;
      ProtectClock = true;
      ProtectControlGroups = true;
      ProtectHome = true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      ProtectSystem = "strict";
      RestrictNamespaces = true;
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
      SystemCallArchitectures = "native";
      SystemCallFilter = "@system-service";
    };
  };

  services.caddy.virtualHosts.${domain}.extraConfig = ''
    reverse_proxy /trpc/* 127.0.0.1:${port}
    reverse_proxy /calendar/* 127.0.0.1:${port}
    reverse_proxy /rss/* 127.0.0.1:${port}
    reverse_proxy /a/* 127.0.0.1:${port}
  '';

  # `redwood-first-admin`, for the owner to run once on a new server.
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "redwood-first-admin" ''
      cd /
      exec ${config.security.wrapperDir}/sudo -u redwood \
        ${pkgs.coreutils}/bin/env DATABASE_URL=${databaseUrl} ORIGIN=${origin} \
        ${main} first-admin
    '')
  ];
}
