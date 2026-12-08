# Agents

This repo is the NixOS flake for the redwood node. Merging to `main` is the deploy: the node pulls `main` every hour and switches to it. `main` must always build.

## Commands

```sh
make check   # lint (nixfmt, statix, deadnix) and nix flake check
make build   # the full system for HOST (default redwood)
make fix     # format
make         # list every target
```

## Rules

- Run `make check` and `make build` before finishing. On a Mac the VM test is only evaluated, not booted; CI boots it.
- Never disable or suppress a lint rule to make a check pass. Fix the code.
- Never run install, partition, or disk commands (`disko`, `disko-install`, `nixos-install`, `nixos-rebuild` against a host) unless the owner explicitly asks.
- No secrets in this repo. It is public so the node can pull it without credentials.
- Commit messages are full sentences ending in a period. Sign off: `git commit -s`.
- Branch names are `<issue>_<slug>`, for example `12_add-backups`.
- Mark a deliberate shortcut with `# ponytail: <ceiling>, <upgrade path>`.
