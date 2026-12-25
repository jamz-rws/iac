# Self-hosted Northern California map tiles (PMTiles + Protomaps assets) and
# loopback-only Valhalla routing engine for the meetup matcher.
{
  config,
  lib,
  pkgs,
  site,
  ...
}:
let
  inherit (config.redwood) domain;
  valhallaPort = "8002";
  databaseUrl = "postgresql:///redwood";
  main = "${lib.getExe pkgs.nodejs_24} ${site.server}/src/main.cjs";
  valhallaConfig =
    pkgs.runCommand "valhalla.json"
      {
        nativeBuildInputs = [
          pkgs.jq
          pkgs.valhalla
        ];
      }
      ''
        valhalla_build_config \
          --mjolnir-tile-dir /var/lib/valhalla/tiles \
          --mjolnir-tile-extract /var/lib/valhalla/valhalla_tiles.tar \
          --mjolnir-max-cache-size 1073741824 \
          --mjolnir-concurrency 4 \
          | jq '.httpd.service.listen = "tcp://127.0.0.1:${valhallaPort}"' \
          > $out
      '';
  syncMaps = pkgs.writeShellApplication {
    name = "redwood-sync-maps";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.gnutar
      pkgs.gzip
      pkgs.jq
      pkgs.nodejs_24
      pkgs.osmium-tool
      pkgs.pmtiles
      pkgs.systemd
      pkgs.valhalla
    ];
    text = ''
      set -euo pipefail
      MAPS_DIR=/var/lib/redwood-maps
      VALHALLA_DIR=/var/lib/valhalla
      WORK="$(mktemp -d)"
      trap 'rm -rf "$WORK"' EXIT

      FORCE="''${1:-}"
      echo "Fetching latest Protomaps build key..."
      BUILD_KEY="$(curl -fsSL https://build-metadata.protomaps.dev/builds.json | jq -r '.[-1].key')"
      if [ "$FORCE" != "--force" ] && [ -f "$MAPS_DIR/norcal.pmtiles" ] && [ -f "$MAPS_DIR/.build-key" ] && [ "$(cat "$MAPS_DIR/.build-key")" = "$BUILD_KEY" ]; then
        echo "Map tiles already up to date ($BUILD_KEY); skipping download."
        exit 0
      fi
      echo "Extracting Northern California PMTiles from $BUILD_KEY..."
      pmtiles extract "https://build.protomaps.com/$BUILD_KEY" \
        "$WORK/norcal.pmtiles" \
        --bbox=-124.6,35.8,-119.0,42.1
      install -m 0644 "$WORK/norcal.pmtiles" "$MAPS_DIR/norcal.pmtiles.tmp"
      mv -f "$MAPS_DIR/norcal.pmtiles.tmp" "$MAPS_DIR/norcal.pmtiles"

      echo "Downloading Protomaps glyphs and sprites..."
      curl -fsSL https://github.com/protomaps/basemaps-assets/archive/refs/heads/main.tar.gz \
        | tar -xz -C "$WORK"
      rm -rf "$MAPS_DIR/fonts.new" "$MAPS_DIR/sprites.new"
      cp -r "$WORK/basemaps-assets-main/fonts" "$MAPS_DIR/fonts.new"
      cp -r "$WORK/basemaps-assets-main/sprites" "$MAPS_DIR/sprites.new"
      chmod -R a+rX "$MAPS_DIR/fonts.new" "$MAPS_DIR/sprites.new"
      rm -rf "$MAPS_DIR/fonts" "$MAPS_DIR/sprites"
      mv "$MAPS_DIR/fonts.new" "$MAPS_DIR/fonts"
      mv "$MAPS_DIR/sprites.new" "$MAPS_DIR/sprites"

      echo "Downloading Geofabrik Northern California OSM extract..."
      curl -fsSL -o "$WORK/norcal-latest.osm.pbf" \
        https://download.geofabrik.de/north-america/us/california/norcal-latest.osm.pbf

      echo "Building Valhalla routing tiles (using $(nproc) threads)..."
      mkdir -p "$WORK/valhalla/tiles"
      valhalla_build_config \
        --mjolnir-tile-dir "$WORK/valhalla/tiles" \
        --mjolnir-tile-extract "$WORK/valhalla/valhalla_tiles.tar" \
        --mjolnir-max-cache-size 1073741824 \
        --mjolnir-concurrency "$(nproc)" \
        > "$WORK/valhalla/build.json"
      valhalla_build_tiles -c "$WORK/valhalla/build.json" "$WORK/norcal-latest.osm.pbf"
      valhalla_build_extract -c "$WORK/valhalla/build.json" -v
      install -o valhalla -g valhalla -m 0644 \
        "$WORK/valhalla/valhalla_tiles.tar" \
        "$VALHALLA_DIR/valhalla_tiles.tar.tmp"
      mv -f "$VALHALLA_DIR/valhalla_tiles.tar.tmp" "$VALHALLA_DIR/valhalla_tiles.tar"
      systemctl restart valhalla.service

      echo "Extracting Northern California hangout places for Postgres..."
      osmium tags-filter -o "$WORK/places.osm.pbf" "$WORK/norcal-latest.osm.pbf" \
        nwr/amenity=restaurant,cafe,pub,bar,biergarten,ice_cream \
        nwr/craft=brewery,winery \
        nwr/leisure=park,garden \
        nwr/tourism=museum,viewpoint,picnic_site \
        nwr/place=city,town
      osmium export --geometry-types=point,polygon -f geojsonseq \
        -o "$WORK/places.geojsonseq" "$WORK/places.osm.pbf"
      node -e '
        const fs = require("node:fs");
        const allowedCraft = new Set(["brewery", "winery"]);
        const allowedAmenity = new Set(["restaurant", "cafe", "pub", "bar", "biergarten", "ice_cream"]);
        const allowedLeisure = new Set(["park", "garden"]);
        const allowedTourism = new Set(["museum", "viewpoint", "picnic_site"]);
        const allowedPlace = new Set(["city", "town"]);
        const lines = fs.readFileSync(process.argv[1], "utf8").split("\n");
        const out = [];
        for (const raw of lines) {
          const line = raw.replace(/^\x1e/, "").trim();
          if (!line) continue;
          let feat;
          try { feat = JSON.parse(line); } catch { continue; }
          const p = feat.properties || {};
          const name = typeof p.name === "string" ? p.name.trim() : "";
          if (!name) continue;
          const g = feat.geometry;
          if (!g) continue;
          let lon, lat;
          if (g.type === "Point") {
            [lon, lat] = g.coordinates;
          } else if (g.type === "Polygon" && g.coordinates[0]?.length) {
            const ring = g.coordinates[0];
            lon = ring.reduce((s, c) => s + c[0], 0) / ring.length;
            lat = ring.reduce((s, c) => s + c[1], 0) / ring.length;
          } else {
            continue;
          }
          if (!Number.isFinite(lat) || !Number.isFinite(lon)) continue;
          let category = "";
          if (allowedCraft.has(p.craft)) category = p.craft;
          else if (allowedAmenity.has(p.amenity)) category = p.amenity;
          else if (allowedLeisure.has(p.leisure)) category = p.leisure;
          else if (allowedTourism.has(p.tourism)) category = p.tourism;
          else if (allowedPlace.has(p.place)) category = "town";
          else continue;
          const street = [p["addr:housenumber"], p["addr:street"]].filter((x) => typeof x === "string" && x.trim()).join(" ").trim();
          const addrCity = typeof p["addr:city"] === "string" ? p["addr:city"].trim() : (category === "town" ? name : "");
          const city = [street, addrCity].filter(Boolean).join(", ");
          const key = feat.id || (category + ":" + name + ":" + lat.toFixed(4) + ":" + lon.toFixed(4));
          out.push({ osmKey: String(key), name, category, city, lat, lon });
        }
        process.stdout.write(JSON.stringify(out));
      ' "$WORK/places.geojsonseq" > "$WORK/places.json"
      cd /
      chgrp redwood "$WORK" "$WORK/places.json"
      chmod 0750 "$WORK"
      chmod 0640 "$WORK/places.json"
      ${config.security.wrapperDir}/sudo -u redwood \
        ${pkgs.coreutils}/bin/env DATABASE_URL=${databaseUrl} \
        ${main} import-places "$WORK/places.json"
      printf '%s\n' "$BUILD_KEY" > "$MAPS_DIR/.build-key.tmp"
      chmod 0644 "$MAPS_DIR/.build-key.tmp"
      mv -f "$MAPS_DIR/.build-key.tmp" "$MAPS_DIR/.build-key"
      echo "Done syncing maps, Valhalla tiles, and meetup places."
    '';
  };
in
{
  users = {
    users.valhalla = {
      isSystemUser = true;
      group = "valhalla";
    };
    groups.valhalla = { };
  };

  environment = {
    etc."valhalla/valhalla.json".source = valhallaConfig;
    systemPackages = [
      pkgs.valhalla
      syncMaps
    ];
  };

  systemd = {
    tmpfiles.rules = [
      "d /var/lib/redwood-maps 0755 root root -"
      "d /var/lib/valhalla 0750 valhalla valhalla -"
    ];

    services = {
      valhalla = {
        description = "Valhalla routing engine (Northern California)";
        wantedBy = [ "multi-user.target" ];
        # Skip cleanly until redwood-sync-maps builds valhalla_tiles.tar.
        unitConfig.ConditionPathExists = "/var/lib/valhalla/valhalla_tiles.tar";
        serviceConfig = {
          User = "valhalla";
          Group = "valhalla";
          ExecStart = "${pkgs.valhalla}/bin/valhalla_service /etc/valhalla/valhalla.json 4";
          Restart = "always";
          RestartSec = 5;
          ReadOnlyPaths = [ "/var/lib/valhalla" ];

          IPAddressAllow = "localhost";
          IPAddressDeny = "any";
          # ZeroMQ lists the network interfaces over netlink when it binds, and
          # aborts without it.
          RestrictAddressFamilies = [
            "AF_UNIX"
            "AF_INET"
            "AF_NETLINK"
          ];
          CapabilityBoundingSet = "";
          LockPersonality = true;
          # MemoryDenyWriteExecute is omitted because Valhalla links LuaJIT.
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

      redwood-sync-maps = {
        description = "Sync Northern California map tiles, Valhalla graph, and meetup places";
        wants = [
          "network-online.target"
          "redwood-backend.service"
        ];
        after = [
          "network-online.target"
          "redwood-backend.service"
        ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${syncMaps}/bin/redwood-sync-maps";
          Nice = 10;
          IOSchedulingClass = "idle";
        };
      };
    };

    timers.redwood-sync-maps = {
      description = "Run redwood-sync-maps on startup and daily";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "2min";
        OnCalendar = "*-*-* 03:30:00";
        Persistent = true;
        RandomizedDelaySec = "15min";
      };
    };
  };

  services.caddy.virtualHosts.${domain}.extraConfig = ''
    handle_path /maps/* {
      root * /var/lib/redwood-maps
      header Cache-Control "public, max-age=86400"
      file_server
    }
  '';
}
