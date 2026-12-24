# The house's public address can change. Keep the domain's A record pointing at
# it; www and quark are CNAMEs to the same name, so they follow.
#
# Not in the VM test: it needs this machine's SSH host key and the internet.
{ config, pkgs, ... }:
{
  # Decrypted at boot with the SSH host key, readable only by root.
  sops.secrets.ddclient.sopsFile = ./secrets.yaml;

  services.ddclient = {
    enable = true;
    protocol = "porkbun";
    domains = [ config.redwood.domain ];
    secretsFile = config.sops.secrets.ddclient.path;
    # The domain has no AAAA record.
    usev6 = "";
    extraConfig = "root-domain=${config.redwood.domain}";
  };

  # ddclient only updates records that exist, so create the quark one if it is missing.
  systemd.services.quark-dns = {
    description = "Create the quark DNS record";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    path = [
      pkgs.curl
      pkgs.jq
    ];
    environment.DOMAIN = config.redwood.domain;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      DynamicUser = true;
      LoadCredential = "keys:${config.sops.secrets.ddclient.path}";
      Restart = "on-failure";
      RestartSec = 60;
    };
    script = builtins.readFile ./quark-dns.sh;
  };
}
