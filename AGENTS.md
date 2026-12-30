# Agents

This file is the full briefing for anyone, human or agent, working in this repo. The people who own this
repo are not Nix users. Assume they know nothing about Nix, and act as the expert: explain what you are
doing in plain language, define a Nix term the first time you use it, and never assume they can debug a
Nix error themselves.

`README.md` is the short human overview. This file is the complete reference. If the two disagree, fix
whichever is wrong.

## What this repo is

This repo describes one physical server, named `redwood`, as code. The server:

- serves the static website [redwoodsociety.org](https://redwoodsociety.org) with the Caddy web server,
  which obtains and renews its own TLS certificate from Let's Encrypt;
- runs the site's backend, a small Node program for member accounts, reached at `/trpc/`, `/calendar/`, and `/a/` through Caddy;
- runs a PostgreSQL 19 database named `redwood`, which holds those accounts;
- runs [Quark](https://github.com/autobutler-org/quark), a private cloud for files and photos, at `quark.redwoodsociety.org` through Caddy;
- updates itself every 5 minutes from the `main` branch of this repo, with no human or CI pushing to it.

**Merging to `main` is the deploy.** There is no deploy command, no deploy workflow, and no credentials.
Within minutes of a commit landing on `main`, the server builds that commit and switches to it. So `main`
must always build, and a careless commit to `main` is a careless change to production.

The website's source lives in a separate public repo, `jamz-rws/redwoodsociety.org`. This repo pins one
exact commit of it and builds it into the server.

## Nix in ten minutes

You need this mental model to work here. Use it to explain things to the owners.

- **Nix** is a build tool and package manager. Every build output lives in `/nix/store` under a path that
  includes a hash of everything that went into it, for example
  `/nix/store/zdwwj91…-nixos-system-redwood-26.11`. Same inputs give the same path, on any machine.
  Nothing in the store is ever modified in place.
- **A derivation** is a build recipe. Files ending in `.drv` in error messages are derivations. "Cannot
  build X.drv" means that recipe's build step failed; scroll up for the real error.
- **nixpkgs** is the giant public collection of recipes (about 100,000 packages) plus the NixOS operating
  system. Almost everything in it is prebuilt and downloaded from the public cache `cache.nixos.org`
  instead of being compiled locally. Only things unique to us (the site, our config files) get built.
- **NixOS** is a Linux distribution where the whole system (packages, services, users, firewall, config
  files in `/etc`) is one build output computed from configuration files. You do not edit `/etc` or run
  `apt install` on a NixOS machine. You change the config and rebuild. Manual changes on the box are lost
  or ignored, which is the point.
- **A generation** is one built version of the system. Switching to a new one keeps the old ones, and you
  can roll back to any of them or pick one in the boot menu. Old generations are deleted after 30 days
  here.
- **A flake** is a Nix project with a standard entry point, `flake.nix`. It declares **inputs** (other
  repos it depends on) and **outputs** (things it can build). `flake.lock` records the exact commit of
  every input. The lock file is what makes builds reproducible, and it must be committed.
- **A module** is a file that sets configuration **options**. `services.postgresql.enable = true;` is
  setting an option that nixpkgs defines. All modules are merged into one configuration. Look options up
  at <https://search.nixos.org/options> (pick the channel matching `flake.nix`), and packages at
  <https://search.nixos.org/packages>. Do not guess option names; check them.
- **The Nix language** is a small, lazy, purely functional language: `{ a = 1; }` is an attribute set
  (a dictionary), `[ 1 2 ]` is a list, `{ pkgs, ... }: { }` is a function taking a set, `"${x}"`
  interpolates, `''…''` is a multi-line string, and `a.b.c = 1;` is shorthand for nested sets. Every
  module here is a function from arguments like `pkgs`, `lib`, and `config` to a set of option values.

## How a change reaches the server

```text
site repo main ──(update.yml, every 15 minutes: bump flake.lock, check, PR, merge)──> iac main
iac main ──(the node's own 5-minute timer: fetch, build, switch)──> redwood
```

1. **Site changes.** `.github/workflows/update.yml` runs every 15 minutes. It runs
   `nix flake update site`, which moves the `site` pin in `flake.lock` to the newest commit on the site
   repo's `main`. If the lock changed, it runs the full check and build. If both pass, it opens a
   PR from the branch `update-flake-lock` and merges it. If not, the `Update` run fails and `main` is
   untouched. The PR may show a `Check` run awaiting approval; ignore it. Every Monday at 10:41 UTC it updates all
   inputs instead, which is how operating system and security updates arrive.
2. **The node pulls.** `system.autoUpgrade` in `modules/base.nix` creates a systemd timer on the node,
   `nixos-upgrade.timer`. Every 5 minutes it fetches `github:jamz-rws/iac` anonymously, builds the system that
   commit describes, and switches to it. Only services whose configuration changed are restarted.
3. **Reboots.** If the new system has a different kernel or initrd than the one currently booted, it
   needs a reboot. Reboots are allowed only between 03:00 and 05:00 US Pacific. Outside that window the
   upgrade run registers the new system for the next boot and otherwise does nothing, so **a commit that
   changes the kernel holds back everything bundled with it until the window**. The log line is
   "Outside of configured reboot window, skipping." This is expected, not a failure. The comparison is
   strict, so a run at exactly 03:00 does not count; the 03:05 run does.
4. **Failures are safe.** If the build fails on the node, it keeps running what it had.

A site merge is live within about 25 minutes in the normal case. GitHub can start scheduled jobs late. Nothing in this path uses a secret; both
repos are public and must stay public.

## Layout

| Path | What it is |
| --- | --- |
| `flake.nix` | Inputs (`nixpkgs`, `disko`, `sops-nix`, `quark`, `site`) and outputs (see below) |
| `flake.lock` | Exact pinned commit of every input. Generated; never hand-edit |
| `pkgs/site.nix` | Recipe that builds the website and its backend from the site repo's `package-lock.json` |
| `modules/base.nix` | Time zone, SSH, firewall, the admin user, self-upgrade, garbage collection |
| `modules/web.nix` | Caddy serving the site. Defines the one custom option, `redwood.domain` |
| `modules/postgres.nix` | PostgreSQL, the `redwood` database and role, nightly backup |
| `modules/maps.nix` | Static `/maps/*` hosting for NorCal PMTiles/glyphs/sprites, loopback-only Valhalla service, and `redwood-sync-maps` |
| `modules/quark.nix` | Quark, a private cloud for files and photos, with its own database |
| `modules/backend.nix` | The backend service, its `/trpc/`, `/calendar/`, `/rss/`, and `/a/` routes in Caddy, and `redwood-first-admin` |
| `hosts/redwood/default.nix` | The machine itself: hostname, domain, `www` redirect, bootloader, drivers |
| `hosts/redwood/disko.nix` | Disk partition layout, used at install time |
| `hosts/redwood/ddns.nix` | Keeps the domain's DNS record on the house's changing public address |
| `hosts/redwood/secrets.yaml` | Encrypted secrets. Edit only with `sops`, never by hand |
| `.sops.yaml` | Which keys can decrypt the secrets |
| `tests/node.nix` | Automated test that boots the six modules in a virtual machine |
| `Makefile` | Every command you need. Run `make` to list them |
| `.github/workflows/check.yml` | CI: lint, VM test, full build on every PR and push to `main` |
| `.github/workflows/update.yml` | The scheduled lock bump described above |
| `.github/dependabot.yml` | Weekly PRs for new GitHub Actions versions. A person merges them |

Flake outputs, all for `x86_64-linux`:

- `nixosConfigurations.redwood`: the full system. `make build` builds it.
- `packages.x86_64-linux.site`: the website, and its backend as a second output named `server`. `make build/site` builds it.
- `checks.x86_64-linux.lint`: `nixfmt --check`, `statix`, and `deadnix` over every `.nix` file.
- `checks.x86_64-linux.node`: the VM test.
- `formatter.x86_64-linux`: what `make fix` runs.

## What is configured, and why

**Website (`pkgs/site.nix`, `modules/web.nix`).** The site is a Vite and React app that prerenders to
static files. The recipe runs the site repo's `npm run build` with Node 24. It produces two separate store
paths: the pages (`build/web`), which are all that Caddy serves, and the backend (`build/server`).
It uses `importNpmLock`, which reads the site's lockfile directly, so there is no dependency hash to
update when the site's dependencies change. It deletes `CNAME` and `404.html`, which exist only for
GitHub Pages, if the site repo still produces them.
Caddy serves the result, compresses responses, and returns a real 404 for unknown paths. Because
`redwood.domain` is a bare domain name, Caddy automatically gets a certificate for it. The test sets it
to `http://localhost` to get plain HTTP instead. `www.redwoodsociety.org` permanently redirects to the
bare domain.

**Maps and routing (`modules/maps.nix`).** Caddy serves static Northern California vector map tiles
(`.pmtiles` with HTTP Range support), Protomaps glyphs, and sprites from `/var/lib/redwood-maps` under
`/maps/*`. The `valhalla` systemd service runs `pkgs.valhalla` on `127.0.0.1:8002` with network access
denied outside localhost (`IPAddressDeny = "any"`) and skips startup until `valhalla_tiles.tar` exists.
`redwood-sync-maps.timer` runs automatically on startup (2 minutes after boot) and daily at 03:30 Pacific
to download the latest Protomaps extract, glyphs/sprites, and Geofabrik NorCal OSM extract, build Valhalla
routing tiles, and import hangout POIs into Postgres. It skips unchanged Protomaps builds unless invoked
manually as `sudo redwood-sync-maps --force`.

**Backend (`modules/backend.nix`).** The systemd service `redwood-backend` runs the backend from the site
repo with Node 24 (it needs 24.7 or later), as the Linux user `redwood`. Before every start it runs its
database migrations, the scripts that create or change tables. It listens only on `127.0.0.1:3000`; Caddy
passes `/trpc/*`, `/calendar/*`, and `/a/*` to it and serves every other path from disk. It has no secrets. The service is locked down
to the Postgres socket and localhost, so it cannot reach the internet; a feature that must will fail until
`IPAddressAllow` changes. The rules about roles and accounts live in the site repo's `src/README.md`.

**Database (`modules/postgres.nix`).** PostgreSQL 19 with one database and one role, both named
`redwood`. It does not listen on the network at all; `lib.mkForce ""` is there because the NixOS module
otherwise forces `localhost`. Access is by "peer authentication" over the local socket: the Linux user
`redwood` is allowed to be the database role `redwood`, with no password. Anything that will use the
database must run as that Linux user. A compressed dump is written nightly at 02:00 Pacific to
`/var/backup/postgresql/` on the same disk.

**Quark (`modules/quark.nix`).** A private cloud for files and photos. Quark's own NixOS module, `services.quark` from the
`quark` input, defines the service, its user, and its database; `modules/quark.nix` turns it on and adds what is
specific to this server. The systemd service `quark` runs as the Linux
user `quark` and uses its own database, also named `quark`, on the same PostgreSQL. It cannot read the `redwood`
tables. It serves plain HTTP on port 8080, which
the firewall keeps closed, and Caddy passes `quark.redwoodsociety.org` to it. The sound of chat's voice rooms does
not go through Caddy: it uses UDP 41911, which the house's router also has to forward to this server.
`services.quark.voiceAddress` in `hosts/redwood/default.nix` tells callers outside the house where to send it. Uploaded files are
in `/var/lib/quark` and are **not** in the nightly dump, which covers only the database. The `quark` input follows Quark's `nix-release`
branch, which gets one commit per release, so the weekly update moves it to the newest release.

**Base (`modules/base.nix`).** SSH accepts keys only, never passwords, and never root. The single admin
user is `jamz`, whose public key is in the file. `jamz` has no password, so `sudo` does not ask for one;
the SSH key is the only credential. The firewall allows inbound TCP 22, 80, and 443, and UDP 41911 for the
sound of Quark's voice rooms (opened in `modules/quark.nix`), and nothing else.
The clock is `America/Los_Angeles` because every user of the site is on Pacific time. The store is
garbage-collected weekly, deleting generations older than 30 days.

**Host (`hosts/redwood`).** A UEFI machine booting with systemd-boot. The kernel module list is a
generic one that boots most hardware. `disko.nix` describes one disk with a 1 GB EFI partition and an
ext4 root, on the node's NVMe drive, `/dev/nvme0n1`.

**Dynamic DNS (`hosts/redwood/ddns.nix`).** The house's public address can change. Every 10 minutes
`ddclient` looks it up and, if it moved, updates the `redwoodsociety.org` A record through Porkbun's API.
`www` and `quark` are CNAMEs to that name, so they follow. `ddclient` cannot create a record, so the `quark-dns`
service creates the `quark` one at boot if it is missing (`journalctl -u quark-dns`). The API keys are in `secrets.yaml`, encrypted. This is not in
the VM test, which has neither the host key nor the internet.

## Commands

On macOS use `gmake` everywhere (`brew install make`); the system `make` is too old and the Makefile
says so. On Linux, `make` is fine.

```sh
gmake              # list every target
gmake check        # lint, plus evaluate every flake output
gmake build        # build the full system for the node (the real test)
gmake build/site   # build only the website
gmake fix          # format all Nix files
gmake update       # update every input in flake.lock
gmake update INPUTS="quark site"  # update only the named inputs
gmake update/site  # update only the site pin
gmake shell        # a shell inside the Nix container, for ad hoc nix commands
gmake clean        # delete result links and the container's Nix store volume
```

How the commands run:

- **Linux with Nix installed:** Nix runs directly, and `make check` boots the VM test.
- **Anywhere else, including every Mac:** Nix runs inside a `linux/amd64` Docker container
  (`nixos/nix`, version pinned in the Makefile), because the node is `linux/amd64`. Docker Desktop must
  be running. The Nix store lives in the Docker volume `iac-nix`, so only the first build is slow. On
  Apple Silicon everything runs under emulation: a first build takes several minutes, later ones a few.
- **The container cannot boot the VM test** (no KVM). There, `make check` evaluates the test, which
  catches typos and bad option names, but does not run it. CI is the only place it boots.

`make build` leaves a `result` symlink. On a Mac it points into the container's store and dangles. It is
gitignored; ignore it.

## Rules

- Run `gmake check` and `gmake build` before saying a change is done. On a Mac, say plainly that the VM
  test was evaluated but not booted.
- `main` must always build. Work on a branch and open a PR; CI must be green before merging. Nothing
  pushes straight to `main`.
- Never run anything that installs to or repartitions a machine (`disko`, `disko-install`,
  `nixos-install`, `nixos-anywhere`, `nixos-rebuild` against a host) unless the owner explicitly asks in
  that conversation. These erase disks.
- Never change `system.stateVersion`. It records the release the node was first installed with and tells
  services how to treat existing data. It is not the system's version and is not bumped on upgrades.
- Never change `services.postgresql.package` to a different major version as an ordinary edit. See
  "Postgres major upgrade" below.
- Never put an unencrypted secret in this repo: no passwords, tokens, or private keys, not even "temporarily". The
  repo is public, and everything in `/nix/store` is readable by every user on the node.
- Never disable or suppress a lint rule to make a check pass. Fix the code.
- Do not hand-edit `flake.lock`. Use the `update` targets.
- Pin GitHub Actions by full commit hash with the version in a comment, as in `@<hash> # v7.0.1`. A tag can
  be moved to different code; a hash cannot. Dependabot updates both.
- Keep it minimal: no option that has only one value, no module with only one user, no tooling added
  "for later". Mark a deliberate shortcut with `# ponytail: <its ceiling>, <the upgrade path>`.
- Comments say why, briefly. American spelling.

## Git and GitHub

- The remote uses an SSH host alias: `git@github-jamz-rws:jamz-rws/iac.git`. Use the same alias for any
  new clone. A plain `git@github.com:` URL authenticates as the wrong account.
- Commit as `jamz <jamz@redwoodsociety.org>`, with GPG signing off. This is set in the repo's local git
  config, which is not versioned; a fresh clone needs
  `git config user.name jamz && git config user.email jamz@redwoodsociety.org && git config commit.gpgsign false`.
- Commit messages are full sentences ending in a period, with a short body explaining why. Always sign
  off: `git commit -s`.
- Branch names are `<issue>_<slug>`, for example `12_add-backups`. Put `Closes #N` in the PR body.
- `update.yml` can merge to `main` every 15 minutes. Run `git pull --rebase` before pushing, and expect `flake.lock`
  to have moved underneath you.
- `main` can require a PR and the `check` status. `update.yml` satisfies both, but not a required approval:
  that would silently stop site and security updates. It also needs "Allow GitHub Actions to create and
  approve pull requests" turned on under Settings → Actions → General.

## Gotchas that will cost you an hour

- **Flakes only see files git knows about.** A new file that is not at least staged (`git add`) does not
  exist as far as Nix is concerned, and the error is a confusing "path does not exist". Stage new files
  before building.
- **Read Nix errors from the bottom up, then scroll up.** The last lines name the top-level thing that
  failed; the actual cause is the first `error:` above. Add `--show-trace` (via `gmake shell`) only if
  the short form is not enough.
- **"No space left on device" on a Mac is Docker's disk, not the Mac's.** Docker Desktop has its own
  fixed-size virtual disk. Raise it in Settings → Resources, or free space inside it. The build needs
  about 6 GB free there. Never prune the owner's Docker data without asking.
- **`statix` rejects repeated top-level keys.** Write `boot = { loader…; initrd…; };`, not two separate
  `boot.x` and `boot.y` lines in the same set.
- **"The option … has conflicting definition values"** means a nixpkgs module already sets that option.
  `lib.mkForce value` overrides it and `lib.mkDefault value` yields to it. Use them deliberately and
  comment why.
- **A lock bump is one-directional.** `nix flake update site` always moves to the newest site commit,
  and `update.yml` does that every 15 minutes. You cannot hold the site at an old commit by editing this repo; the
  fix for a bad site commit is to revert it in the site repo.
- **Rolling back on the node lasts under 5 minutes** unless `main` is also fixed, because the next upgrade
  run rebuilds `main`.
- **Editing files on the node does nothing durable.** `/etc` is generated. Change the repo.
- **The site builds with nixpkgs' Node 24**, not the exact patch version in the site's `.nvmrc`.
- **Changing `disko.nix` does not repartition an installed machine**, but it does define the mounted
  filesystems. Do not change it for an installed node without the owner.

## Recipes

**"I merged a site change and it is not live."** Check in order: the latest `Update` workflow run
(`gh run list -R jamz-rws/iac -w Update`); whether `flake.lock`'s `site` `rev` on `main` matches the
site repo's newest commit; then the node (below). A failed check or build in `update.yml` means the site
commit does not build under Nix; reproduce with `gmake update/site && gmake build/site`.

**Update only some inputs.** The Update workflow's "Run workflow" form has a box for each input, and one for everything.
`site` is ticked by default. An input added to `flake.nix` needs its own box in `update.yml`.

**Install a command-line tool on the node.** Add `environment.systemPackages = [ pkgs.htop ];` to
`modules/base.nix` (take `pkgs` in the function arguments).

**Open a port.** Add it to `networking.firewall.allowedTCPPorts` in `modules/base.nix`. Ask why first;
almost nothing should need this.

**Add a redirect or another domain.** Add a `services.caddy.virtualHosts."name".extraConfig` entry, as
the `www` redirect in `hosts/redwood/default.nix` does. DNS for that name must point at the node or
Caddy cannot get its certificate.

**Add a service.** Search <https://search.nixos.org/options> for an existing NixOS module first; there
almost always is one, and enabling it is a few lines. Put it in a new file under `modules/`, import it
from `hosts/redwood/default.nix` and from `tests/node.nix`, add an assertion to the test's `testScript`
(a Python script; `machine.succeed("…")` runs a shell command in the VM and fails the test on non-zero
exit), and `git add` the new file before building.

**Give something access to the database.** Run it as the Linux user `redwood` and connect over the
socket with no host and no password (`postgresql:///redwood`).

**Add or change a secret (an API key, a password).** Talk to the owner first. Secrets are committed
encrypted in `hosts/redwood/secrets.yaml` and decrypted on the node with its SSH host key, by `sops-nix`.
Edit the file with
`SOPS_AGE_KEY=$(ssh-to-age -private-key -i ~/.ssh/id_redwood) sops hosts/redwood/secrets.yaml`, and use it through `config.sops.secrets.<name>.path`, as `ddns.nix` does. Reinstalling the node gives it a new
host key: put its age form (from `ssh-to-age`) in `.sops.yaml` and run `sops updatekeys` on the file, or
the node cannot decrypt anything.

**Create the first admin.** Once, on a new server: log in and run `redwood-first-admin`. It prints an invite
link that works once, for 7 days. Open it and choose a username and password. The command refuses once an
admin exists. Then invite a second admin from `/members/`: a lone admin who forgets their password has
nobody to make them a reset link.

**Update Quark sooner than the weekly update.** Run the Update workflow with only `quark` ticked:
`gh workflow run Update -R jamz-rws/iac -f quark=true -f site=false`. This leaves `nixpkgs`, and so the kernel, alone. Quark changes its database tables when it starts, and rolling
back the system does not undo that.

**Set up Quark, once.** Open <https://quark.redwoodsociety.org> and create the first account, which is the admin.
Do it soon after the first deploy: until then, anyone who opens the address can.

**Move to a new NixOS release** (for example 26.11 to 27.05). Change the branch in `nixpkgs.url` in
`flake.nix`, run `gmake update`, read that release's notes for breaking changes, fix what `gmake check`
and `gmake build` report, and leave `system.stateVersion` alone. Do this in a PR, never bundled with
other work.

**Postgres major upgrade.** Changing `package` to a new major starts a server that cannot read the old
data directory, and the database is down until it is migrated. It needs a planned procedure (dump and
restore, or `pg_upgrade`), a verified backup, and the owner present. Never do it as a side effect.

**Add a second machine.** Create `hosts/<name>/` with its own `default.nix` and `disko.nix`, add
`nixosConfigurations.<name>` to `flake.nix`, and build it with `gmake build HOST=<name>`. The
self-upgrade already follows the hostname.

**Pause updates.** To stop lock bumps: `gh workflow disable Update -R jamz-rws/iac`. To stop the node
upgrading itself until its next switch or reboot: `sudo systemctl stop nixos-upgrade.timer` on the node.
Tell the owner either is in effect, and undo it.

## Operating the node

Log in with `ssh jamz@<address>`. `sudo` needs no password.

```sh
systemctl status nixos-upgrade.timer        # when the next self-upgrade runs
journalctl -u nixos-upgrade.service -e      # what the last one did, and any build error
sudo systemctl start nixos-upgrade.service  # upgrade now instead of waiting
readlink /run/current-system                # the store path of the running system
nixos-rebuild list-generations              # history of system versions
sudo nixos-rebuild switch --rollback        # go back one generation (then fix main)
systemctl status caddy postgresql redwood-backend valhalla quark  # service health
journalctl -u quark -e                      # Quark logs
journalctl -u valhalla -e                   # Valhalla routing logs
journalctl -u redwood-sync-maps -e          # map tile and places sync logs
systemctl status redwood-sync-maps.timer    # when the next map sync runs
journalctl -u redwood-backend -e            # backend and migration logs
journalctl -u ddclient -e                   # dynamic DNS updates
redwood-first-admin                         # invite link for the first admin, on a new server only
journalctl -u caddy -e                      # web server and certificate logs
sudo -u redwood psql                        # a database prompt as the redwood role
ls -l /var/backup/postgresql/               # nightly dumps
```

`readlink /run/current-system` should match the path `gmake build` or CI prints for the same commit.
That is how you confirm exactly which commit the node is running.

To restore the database from a dump:
`zcat /var/backup/postgresql/redwood.sql.gz | sudo -u redwood psql redwood`. This replays the dump into
the existing database; confirm with the owner before running it against live data.

**Rolling back the system does not undo database migrations.** The older backend then runs against the newer
tables. Migrations in the site repo must therefore keep working with the previous version: add first, and
remove in a later deploy.

Reinstalling on new hardware is documented step by step in `README.md`. It is an owner-run procedure and
erases the database.

## What has and has not been proven

- Proven in CI: the full system builds; in a VM, Caddy serves the site's `index.html` with a 200,
  returns 404 for an unknown path, and `psql` connects as `redwood`.
- Checked in the VM by CI on every change: `/trpc/me` answers through Caddy, unknown `/calendar/*` and `/a/*` paths return 404 from the backend, `redwood-first-admin` prints
  a link, and the backend's files are not served.
- Proven locally: the Mac container build produces the same store path as CI.
- Seen on the real server (December 2026): the install, certificate issuance, the self-upgrade fetching
  and building new commits, a kernel change waiting for a reboot, and a clean manual reboot into it.
- Not yet seen on the real server: an automatic reboot in the 03:00 to 05:00 window, an upgrade applied
  live without a reboot, the nightly backup, a restore from it, and the backend. Treat the first occurrence
  of each as a test and watch it.

## Known limits

- Nothing rolls back automatically. A system that builds and boots but misbehaves stays until someone
  acts. The VM test is the only gate, so extend it when adding anything that can break.
- Quark's uploaded files are not backed up.
- Database dumps are on the same disk as the database. There is no off-box copy yet.
- A system rollback does not roll back the database.
- Both repos must stay public, or the node and CI need credentials they do not have.
