# Single disk, GPT: an EFI system partition and an ext4 root.
{
  disko.devices.disk.main = {
    # The node's one NVMe disk. Before reinstalling on other hardware, confirm it
    # with `lsblk`; disko-install's `--disk main /dev/...` overrides this.
    device = "/dev/nvme0n1";
    type = "disk";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        root = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/";
          };
        };
      };
    };
  };
}
