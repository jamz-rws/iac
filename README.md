# Redwood Society infrastructure

The NixOS configuration for `redwood`, one physical x86_64 server. It serves [redwoodsociety.org](https://redwoodsociety.org) with Caddy, which gets its TLS certificate from Let's Encrypt, and runs the site's backend for member accounts, which stores them in Postgres.

The node updates itself. Every 5 minutes it builds the `main` branch of this repo and switches to it. It builds on the box; there is no binary cache of our own.

```
site repo main ──(every 15 minutes: update.yml bumps flake.lock, checks, builds)──> iac main
iac main ──(every 5 minutes: system.autoUpgrade on the node)──> redwood
```

A site merge reaches the node within about 25 minutes. Deploying needs no credentials: both repos are public. Reboots, when an upgrade needs one, happen between 03:00 and 05:00 Pacific. The node's clock is US Pacific (`America/Los_Angeles`), so that window and the 02:00 Postgres backup are Pacific local time.

## Layout

| Path                        | What it is                                    |
| --------------------------- | --------------------------------------------- |
| `flake.nix`                 | Inputs (nixpkgs, disko, Quark, the site)      |
| `pkgs/site.nix`             | The site and its backend                      |
| `modules/base.nix`          | SSH, firewall, admin user, self-upgrades      |
| `modules/web.nix`           | Caddy serving the site                        |
| `modules/postgres.nix`      | Postgres and its nightly backup               |
| `modules/quark.nix`         | Quark, a private cloud, and its database      |
| `modules/backend.nix`       | The backend service, and Caddy's route to it  |
| `hosts/redwood/default.nix` | The host: hostname, domain, boot              |
| `hosts/redwood/disko.nix`   | The disk layout                               |
| `hosts/redwood/ddns.nix`    | Dynamic DNS, with keys in `secrets.yaml`      |
| `tests/node.nix`            | VM test of the five modules                   |

## Develop

```sh
make build        # the full system (this is the build test)
make build/site   # just the site
make check        # lint and nix flake check
make fix          # format
make update       # every input
make update INPUTS="quark site"  # just these
make update/site  # just the site
make shell        # a shell in the Nix container
make clean        # result links and the Nix volume
```

`make` with no target lists these. It needs GNU Make 3.82 or newer; on a Mac, `brew install make` and use `gmake`.

On Linux with Nix installed, the targets run Nix directly. Anywhere else, including a Mac, they run Nix in a `linux/amd64` Docker container, because the node is `linux/amd64`. Start Docker Desktop first. The Nix store lives in a Docker volume, so only the first build is slow. On Apple Silicon that first build runs under emulation and takes a while, and the volume needs about 6 GB free in Docker Desktop's disk.

The container has no KVM, so `make check` there evaluates the VM test without booting it. CI boots it.

## Create the first admin

Once, on a new server, log in with SSH and run:

```sh
redwood-first-admin
```

It prints an invite link that works once, for 7 days. Open it to choose a username and password. Then invite a second admin at `/members/`: if a lone admin forgets their password, nobody can make them a reset link.

## Reinstalling

The server is already installed. These steps are for replacing it. They erase the disk you name, including the database.

1. Boot the stock NixOS minimal installer from USB on the box. Get it on the network.
2. Find the disk with `lsblk`. If it is not `/dev/nvme0n1`, change `device` in `hosts/redwood/disko.nix` and merge that, so the node's own config agrees with the disk.
3. Optionally run `nixos-generate-config --no-filesystems --show-hardware-config` and copy the kernel modules and CPU microcode settings into `hosts/redwood/default.nix`. The generic list there boots most machines.
4. Install. `--disk main` names the disk in `disko.nix`; `--write-efi-boot-entries` makes the box boot the new system.

   ```sh
   sudo nix --extra-experimental-features 'nix-command flakes' run 'github:nix-community/disko/latest#disko-install' -- \
     --write-efi-boot-entries --flake github:jamz-rws/iac#redwood --disk main /dev/XXX
   ```

5. Remove the USB stick, reboot, and `ssh jamz@<ip>`.

## Rollback

On the node, `sudo nixos-rebuild switch --rollback`, or pick the previous generation in the boot menu. That lasts only until the next upgrade, at most 5 minutes later, so also revert the bad commit on `main`, or stop `nixos-upgrade.timer` first.

This does not undo database migrations. The older backend runs against the newer tables, so a migration has to keep working with the version before it.

## Known limits

- No automatic health-checked rollback. A system that builds but misbehaves stays until someone acts.
- Postgres data is not rolled back with the system, and its backups are on the same disk. There is no off-box copy yet.
- The repo must stay public, or the node needs a token to pull it.

The code is [MIT-0](LICENSE).
