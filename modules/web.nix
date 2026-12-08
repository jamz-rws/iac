# Caddy serves the static site. A bare domain gets automatic ACME TLS; an
# http:// address (used by the VM test) serves plain HTTP.
{
  config,
  lib,
  site,
  ...
}:
{
  options.redwood.domain = lib.mkOption {
    type = lib.types.str;
    example = "redwoodsociety.org";
    description = "Caddy site address for the static site.";
  };

  config.services.caddy = {
    enable = true;
    # file_server answers an unknown path with a real 404 status.
    virtualHosts.${config.redwood.domain}.extraConfig = ''
      encode zstd gzip
      root * ${site}
      file_server
    '';
  };
}
