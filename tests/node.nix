# Boots the node's modules in a VM (no disko, no bootloader) and checks the
# site, the database, and the backend. Needs KVM.
{ pkgs, site }:
pkgs.testers.runNixOSTest {
  name = "node";
  node.specialArgs = { inherit site; };
  nodes.machine = {
    imports = [
      ../modules/base.nix
      ../modules/web.nix
      ../modules/postgres.nix
      ../modules/backend.nix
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

    # The unit is active only after its migrations ran. The port opens a moment later.
    machine.wait_for_unit("redwood-backend.service")
    machine.wait_for_open_port(3000)
    me = machine.succeed("curl -sf http://localhost/trpc/me").strip()
    assert me == '{"result":{"data":null}}', me
    machine.succeed("curl -sf http://localhost/login/ | cmp - ${site}/login/index.html")
    machine.succeed("redwood-first-admin | grep -q '^http://localhost/invite/#.'")
    # /calendar/*, /rss/*, and /a/* proxy to the backend (unknown tokens/codes return 404).
    for path in ["calendar/no-such-token.ics", "rss/no-such-token.xml", "a/no-such-code"]:
        machine.succeed(f"test $(curl -s -o /dev/null -w '%{{http_code}}' http://localhost/{path}) = 404")
    # The backend's own files are not part of the website.
    for path in ["src/main.cjs", "server/src/main.cjs", "db/migrations/0000_accounts.sql"]:
        machine.succeed(f"test $(curl -s -o /dev/null -w '%{{http_code}}' http://localhost/{path}) = 404")
  '';
}
