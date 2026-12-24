# Quark, a private cloud for files and photos. It has its own database on the
# Postgres in postgres.nix, and runs as the OS user `quark` because peer auth
# maps that to the role. Uploaded files are in /var/lib/quark.
{
  config,
  lib,
  pkgs,
  quark,
  ...
}:
let
  inherit (config.redwood) domain;
  # The VM test's domain already has its http://.
  host =
    if lib.hasInfix "://" domain then
      lib.replaceStrings [ "://" ] [ "://quark." ] domain
    else
      "quark.${domain}";
  port = "8080";
in
{
  users.users.quark = {
    isSystemUser = true;
    group = "quark";
    home = "/var/lib/quark";
  };
  users.groups.quark = { };

  services = {
    postgresql = {
      ensureDatabases = [ "quark" ];
      ensureUsers = [
        {
          name = "quark";
          ensureDBOwnership = true;
        }
      ];
    };
    # The database only. Uploaded files are not backed up.
    postgresqlBackup.databases = [ "quark" ];
    caddy.virtualHosts.${host}.extraConfig = "reverse_proxy 127.0.0.1:${port}";
  };

  systemd.services.quark = {
    description = "Quark personal cloud";
    wantedBy = [ "multi-user.target" ];
    # wants, not requires: if Postgres is late or restarts, keep retrying.
    wants = [ "postgresql.target" ];
    after = [ "postgresql.target" ];
    # Quark's own backups run these.
    path = [
      config.services.postgresql.package
      pkgs.exiftool
      pkgs.restic
    ];
    environment = {
      QUARK_DATABASE_URL = "postgres:///quark?host=/run/postgresql";
      # Plain HTTP for Caddy. The firewall keeps the port closed.
      QUARK_INSECURE = "true";
      PORT = port;
      GIN_MODE = "release";
      # Quark loads libheif by name to show iPhone photos.
      LD_LIBRARY_PATH = lib.makeLibraryPath [ pkgs.libheif ];
    };
    serviceConfig = {
      User = "quark";
      Group = "quark";
      StateDirectory = "quark";
      StateDirectoryMode = "0750";
      WorkingDirectory = "/var/lib/quark";
      ExecStart = "${lib.getExe quark} serve";
      Restart = "always";
      RestartSec = 5;

      CapabilityBoundingSet = "";
      LockPersonality = true;
      NoNewPrivileges = true;
      PrivateDevices = true;
      PrivateTmp = true;
      ProtectControlGroups = true;
      ProtectHome = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      ProtectSystem = "strict";
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
    };
  };
}
