{
  imports = [
    ./disko.nix
    ./ddns.nix
    ../../modules/base.nix
    ../../modules/web.nix
    ../../modules/postgres.nix
    ../../modules/maps.nix
    ../../modules/backend.nix
    ../../modules/quark.nix
  ];

  networking.hostName = "redwood";
  redwood.domain = "redwoodsociety.org";
  # The house's router forwards the voice port here. This is where callers
  # outside send the sound of Quark's voice rooms; the name follows ddns.nix.
  services.quark.voiceAddress = "quark.redwoodsociety.org";
  # GitHub Pages redirected www to the bare domain; keep old links working.
  services.caddy.virtualHosts."www.redwoodsociety.org".extraConfig = ''
    redir https://redwoodsociety.org{uri} permanent
  '';

  nixpkgs.hostPlatform = "x86_64-linux";
  boot = {
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;
    # Generic storage and USB drivers. `nixos-generate-config --no-filesystems`
    # on the box gives the exact list.
    initrd.availableKernelModules = [
      "ahci"
      "nvme"
      "xhci_pci"
      "usbhid"
      "usb_storage"
      "sd_mod"
    ];
  };
  hardware.enableRedistributableFirmware = true;

  # The release this node was first installed with. Never bump it.
  system.stateVersion = "26.11";
}
