# Quark, a private cloud for files and photos, through the NixOS module its
# releases ship. The module runs it as the OS user `quark` with its own database
# on the Postgres in postgres.nix. Uploaded files are in /var/lib/quark.
{ config, lib, ... }:
let
  inherit (config.redwood) domain;
  # The VM test's domain already has its http://.
  host =
    if lib.hasInfix "://" domain then
      lib.replaceStrings [ "://" ] [ "://quark." ] domain
    else
      "quark.${domain}";
in
{
  services = {
    # Plain HTTP for Caddy. The firewall keeps the port closed.
    quark.enable = true;
    # The database only. Uploaded files are not backed up.
    postgresqlBackup.databases = [ "quark" ];
    caddy.virtualHosts.${host}.extraConfig =
      "reverse_proxy 127.0.0.1:${toString config.services.quark.port}";
  };

  # The sound of voice rooms, which Caddy cannot carry. Encrypted end to end.
  # The module's openFirewall would also open the web and casting ports.
  networking.firewall.allowedUDPPorts = [ config.services.quark.voicePort ];

  # The module requires Postgres. Want it instead: if Postgres is late or
  # restarts, Quark keeps retrying. Five seconds apart, because systemd gives up
  # on a service that starts more than 5 times in 10 seconds.
  systemd.services.quark = {
    requires = lib.mkForce [ ];
    wants = [ "postgresql.target" ];
    serviceConfig.RestartSec = lib.mkForce 5;
  };
}
