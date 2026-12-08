# Boots the node's modules in a VM (no disko, no bootloader) and checks the
# site and the database. Needs KVM.
{ pkgs, site }:
pkgs.testers.runNixOSTest {
  name = "node";
  node.specialArgs = { inherit site; };
  nodes.machine = {
    imports = [
      ../modules/base.nix
      ../modules/web.nix
      ../modules/postgres.nix
    ];
    # Plain HTTP: the VM cannot get an ACME certificate.
    redwood.domain = "http://localhost";
  };
  testScript = ''
    machine.wait_for_unit("caddy.service")
    machine.wait_for_open_port(80)
    machine.succeed("curl -sf http://localhost/ | cmp - ${site}/index.html")
    machine.succeed("test $(curl -s -o /dev/null -w '%{http_code}' http://localhost/no-such-page) = 404")

    machine.wait_for_unit("postgresql-setup.service")
    machine.succeed("runuser -u redwood -- psql -tAc 'select 1' | grep -qx 1")
  '';
}
