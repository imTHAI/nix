{ pkgs, vars, ... }: {
  # Fujitsu LIFEBOOK E556 (Skylake, HD 520), dual boot with Windows. Playground to
  # see how NixOS copes with real laptop hardware, unlike the jakku/hoth VMs.
  # Nothing here reads nix-private: the machine travels and holds no GitHub key.
  imports = [
    ../../system/common.nix
    ./hardware.nix
    ./theme
  ];

  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.limine = {
    enable = true;
    # Unlimited by default, and every generation can add a kernel and an initrd
    # to the 2 GB ESP.
    maxGenerations = 10;
    # Limine does not detect other systems. The GUID is the partition GUID of the
    # Windows ESP, stable across disk renumbering.
    extraEntries = ''
      /Windows
          protocol: efi
          path: guid(eeb36cac-60a4-4e99-b5f2-ed47552e4df7):/EFI/Microsoft/Boot/bootmgfw.efi
    '';
  };

  # The firmware advertises a TPM that the kernel fails to initialise. systemd then
  # waits 90 s for it, once in the initrd and once more in the main system.
  boot.kernelParams = [ "systemd.tpm2_wait=0" ];

  networking.hostName = "naboo";

  time.timeZone = "Europe/Paris";
  # Windows keeps the RTC in local time; without this the clock shifts by one or
  # two hours at every switch between the two systems.
  time.hardwareClockInLocalTime = true;

  i18n.defaultLocale = "fr_FR.UTF-8";
  # Belgian keyboard, on the text consoles and in GNOME.
  console.keyMap = "be-latin1";
  services.xserver.xkb.layout = "be";

  # GNOME brings NetworkManager, Bluetooth and power-profiles-daemon along.
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;

  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };

  # Hardware video decoding: iHD is the maintained VA-API driver for Skylake.
  hardware.graphics = {
    enable = true;
    extraPackages = [ pkgs.intel-media-driver ];
  };
  environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";

  services.fwupd.enable = true;
  services.thermald.enable = true;
  # Built-in O2 Micro smartcard reader.
  services.pcscd.enable = true;
  # No swap partition (hibernation is out of scope); this only absorbs peaks.
  zramSwap.enable = true;

  users.users.${vars.user.name} = {
    isNormalUser = true;
    description = vars.user.fullname;
    extraGroups = [ "wheel" "networkmanager" ];
    shell = pkgs.zsh;
    # kamino's public key.
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFsK1AGoL7+f6GjpRFEJE+OIdU1W6o+ZR1GXk+XybnSK pbear@kamino"
    ];
  };

  # Unlike the VMs, this machine joins networks nobody here controls.
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  programs.zsh.enable = true;
  programs.firefox.enable = true;

  # Hardware checks: vainfo, lsusb, lspci, battery and wakeup statistics.
  environment.systemPackages = with pkgs; [ libva-utils usbutils pciutils powertop ];

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  nix.optimise.automatic = true;

  system.stateVersion = "27.05";
}
