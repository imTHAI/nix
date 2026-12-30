# Kernel modules come from `nixos-generate-config` on the Fujitsu LIFEBOOK E556;
# the disk layout is described in docs/superpowers/specs/2026-12-30-naboo-design.md.
{ config, lib, modulesPath, ... }: {
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot.initrd.availableKernelModules = [ "xhci_pci" "ahci" "usb_storage" "sd_mod" "rtsx_pci_sdmmc" ];
  boot.kernelModules = [ "kvm-intel" ];

  # Not encrypted, by choice: test machine, nothing sensitive on it. Going back to
  # LUKS needs "i8042" and "atkbd" in boot.initrd.kernelModules first: the built-in
  # keyboard was dead at the passphrase prompt without them.
  fileSystems."/" = {
    device = "/dev/disk/by-partlabel/naboo-root";
    fsType = "ext4";
  };

  # NixOS has its own ESP. The Windows one (sda1) is only 100 MB and stays
  # unmounted, so no rebuild can ever write to it.
  fileSystems."/boot" = {
    device = "/dev/disk/by-partlabel/naboo-boot";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" ];
  };

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.enableRedistributableFirmware = true;
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
