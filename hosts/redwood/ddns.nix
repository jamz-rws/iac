# The house's public address can change. Keep the domain's A record pointing at
# it; www is a CNAME to the same name, so it follows.
#
# Not in the VM test: it needs this machine's SSH host key and the internet.
{ config, ... }:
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
}
