# Boots the node's modules in a VM (no disko, no bootloader) and checks the
# site, the databases, maps/routing, the backend, and Quark. Needs KVM.
{
  pkgs,
  site,
  quarkModule,
}:
pkgs.testers.runNixOSTest {
  name = "node";
  node.specialArgs = { inherit site; };
  nodes.machine = {
    imports = [
      quarkModule
      ../modules/base.nix
      ../modules/web.nix
      ../modules/postgres.nix
      ../modules/maps.nix
      ../modules/backend.nix
      ../modules/quark.nix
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
    # /maps/* serves static archives with HTTP Range support; Valhalla skips cleanly without tiles.
    machine.succeed("test $(curl -s -o /dev/null -w '%{http_code}' http://localhost/maps/no-such-file.pmtiles) = 404")
    machine.succeed("printf '0123456789abcdef' > /var/lib/redwood-maps/probe.pmtiles")
    machine.succeed("test $(curl -s -o /dev/null -w '%{http_code}' -H 'Range: bytes=0-7' http://localhost/maps/probe.pmtiles) = 206")
    machine.succeed("valhalla_service --version")
    machine.succeed("test $(systemctl show -p ActiveState --value valhalla.service) != failed")
    # With tiles, even an empty archive, it runs and answers under its sandbox.
    machine.succeed("tar cf /var/lib/valhalla/valhalla_tiles.tar -T /dev/null")
    machine.succeed("systemctl start valhalla.service")
    machine.wait_until_succeeds("curl -sf http://127.0.0.1:8002/status | grep -q version", timeout=60)
    machine.succeed("systemctl is-enabled redwood-sync-maps.timer | grep -qx enabled")
    # The backend's own files are not part of the website.
    for path in ["src/main.cjs", "server/src/main.cjs", "db/migrations/0000_accounts.sql"]:
        machine.succeed(f"test $(curl -s -o /dev/null -w '%{{http_code}}' http://localhost/{path}) = 404")

    machine.wait_for_unit("quark.service")
    machine.wait_until_succeeds("curl -sf http://localhost:8080/api/v0/health | grep -q '\"healthy\":true'", timeout=120)
    machine.succeed("curl -sf http://localhost:8080/ | grep -q flutter_bootstrap.js")
    machine.succeed("curl -sf -H 'Host: quark.localhost' http://localhost/ | grep -q flutter_bootstrap.js")
    # Voice rooms' sound comes straight to Quark. Its web port stays closed.
    rules = machine.succeed("iptables -S nixos-fw")
    assert "-p udp -m udp --dport 41911 " in rules, rules
    assert "--dport 8080 " not in rules, rules
    # Each service reaches only its own database.
    machine.succeed("runuser -u quark -- psql -tAc 'select 1' | grep -qx 1")
    table = machine.succeed(
        "runuser -u redwood -- psql -tAc \"select format('%I.%I', schemaname, tablename) from pg_tables "
        "where schemaname not in ('pg_catalog', 'information_schema') limit 1\""
    ).strip()
    assert table, "the redwood database has no tables"
    machine.succeed(f"runuser -u redwood -- psql -tAc 'select count(*) from {table}'")
    machine.fail(f"runuser -u quark -- psql redwood -tAc 'select count(*) from {table}'")
  '';
}
