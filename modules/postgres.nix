# One database and a matching role, reachable only over the unix socket with
# peer auth: the OS user `redwood` is the database role `redwood`.
#
# Major upgrades are manual: bumping `package` does not migrate the data
# directory. Data in /var/lib/postgresql is outside NixOS generation rollback;
# rolling back the system does not roll back the database.
{ lib, pkgs, ... }:
{
  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_19;
    ensureDatabases = [ "redwood" ];
    ensureUsers = [
      {
        name = "redwood";
        ensureDBOwnership = true;
      }
    ];
    # No TCP listener at all. The module sets "localhost" unconditionally.
    settings.listen_addresses = lib.mkForce "";
  };

  # The OS user that peer auth maps to the role. Whatever consumes the
  # database later runs as this user.
  users.users.redwood = {
    isSystemUser = true;
    group = "redwood";
  };
  users.groups.redwood = { };

  # ponytail: backups sit on the same disk as the data, add an off-box copy
  # (restic or rsync to another host) before the data matters.
  services.postgresqlBackup = {
    enable = true;
    databases = [ "redwood" ];
    startAt = "*-*-* 02:00:00";
  };
}
