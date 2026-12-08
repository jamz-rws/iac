# What every node gets: key-only SSH, a firewall, an admin user, and
# hourly self-upgrades from the committed flake on GitHub.
{ config, ... }:
{
  # Users are in US Pacific time, so the reboot window and the nightly
  # Postgres backup are Pacific local time.
  time.timeZone = "America/Los_Angeles";

  nix = {
    settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };

  # Pull, not push: the node builds whatever main's flake.lock pins. No
  # --update-input flags, so a lock bump must land on main to reach the node.
  system.autoUpgrade = {
    enable = true;
    flake = "github:jamz-rws/iac#${config.networking.hostName}";
    dates = "hourly";
    allowReboot = true;
    rebootWindow = {
      lower = "03:00";
      upper = "05:00";
    };
  };

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  networking.firewall.allowedTCPPorts = [
    22
    80
    443
  ];

  users.users.jamz = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGrnyv4J5o3IyhvEhl+K88T9XVr0f7HKpj3S6UtZ2B59 jamz@redwoodsociety.org"
    ];
  };
  # jamz has no password (there are no secrets in this repo), so sudo cannot
  # ask for one. The SSH key is the credential.
  security.sudo.wheelNeedsPassword = false;
}
