{ pkgs, pkgs-unstable, ... }:

{
  imports = [ ./hardware-configuration.nix ];

  boot.loader = {
    systemd-boot = {
      enable = true;
      configurationLimit = 10;
    };
    efi = {
      canTouchEfiVariables = true;
      efiSysMountPoint = "/boot";
    };
  };

  networking = {
    hostName = "nezha";
    networkmanager.enable = true;
  };

  time.timeZone = "Asia/Shanghai";

  i18n = {
    defaultLocale = "zh_CN.UTF-8";
    supportedLocales = [
      "en_US.UTF-8/UTF-8"
      "zh_CN.UTF-8/UTF-8"
    ];
  };

  nixpkgs.config.allowUnfree = true;

  services.openssh.enable = true;
  services.fstrim.enable = true;
  services.tailscale = {
    enable = true;
    openFirewall = true;
    extraSetFlags = [ "--operator=lning" ];
  };


  powerManagement.cpuFreqGovernor = "powersave";
  zramSwap.enable = true;

  programs.fish.enable = true;
  programs.nix-ld.enable = true;

  users.users.lhh = {
    isNormalUser = true;
    uid = 1000;
    home = "/home/lhh";
    extraGroups = [ "wheel" "networkmanager" ];
    shell = pkgs.fish;
    openssh.authorizedKeys.keys = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCvkJHx/BMm+HOW9+ObsqNiM+EanYdefw3a1jRJIcM6+6EC9aKe7H9Vc2SikBwwtsVt93kJDGqJg36qsPSNeMKogx/zRvS9qaqfd4hmRhVvioI4EhHWTcGtVfcGyIq1R1XMqp1W0l1KHgtYsuQ8s8cHelmKaQqoxrg8ga1wKyIORMBsq8RAcwQUWgrNOmezWSAvACxseGEiyfcFWgV5S7FYZXZXahp3swbnb7i7XFfAsd4RSEW+ZKUDvOrrnXkxeafqdPkUMzffPtOPWFQb8bsicjHcHlnWgCeEC+PqP1ckyjzV0Sleec6WrsvWSUOrF2doeha3012LcOYHQ7ymrPzXqZaEyQZbjeBKrCk70TWxJNBFFKJ/SeR3Ko0oplmYWdG/zZ+JllieNmRTbHsvNUsD0XmHYxvVfSXwv7fkIYqlRmqHrE3jwFmbAfBhL/kW/0t6kCjus9qT4urkSuvo14zqnqLLWjaiHw8Yld38qw+JpvjPFNNjEcEj1qzqOrqQChEPDo3NR97IcfZGDt6JVg43q7h1ZcKInEoQiSCqK/k0N5iQMeXxdHmSjkrwyxvA88F/5kSdiNv9SZ200k6NGCvA2F/6NEZBMONiepZ5zYKSI3jG5LEYqWsL/p+24DeaFyqLnNVTA5jlNyUU3iqZQ0tJLISbnMUc6iNtOkW9GLlT9w== liuxiaobo666233@gmail.com"
    ];
  };

  users.users.lning = {
    isNormalUser = true;
    home = "/home/lning";
    extraGroups = [ "networkmanager" ];
    packages = [
      pkgs-unstable.codex
      pkgs-unstable.opencode
      pkgs.fd
      pkgs.htop
      pkgs.jq
      pkgs.nodejs
      pkgs.pnpm
      pkgs.python3
      pkgs.ripgrep
      pkgs.tmux
    ];
  };

  security.sudo.extraRules = [{
    users = [ "lhh" ];
    commands = [{
      command = "ALL";
      options = [ "NOPASSWD" ];
    }];
  }];

  environment.localBinInPath = true;

  environment.systemPackages = with pkgs; [
    curl
    efibootmgr
    ethtool
    git
    nvme-cli
    parted
    pciutils
    smartmontools
    usbutils
    vim
    wget
  ];

  environment.sessionVariables = {
    NH_OS_FLAKE = "/home/lhh/github/MyFlake";
  };

  nix = {
    settings = {
      experimental-features = [ "nix-command" "flakes" ];
      auto-optimise-store = true;
      trusted-users = [ "root" "lhh" ];
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };

  system.stateVersion = "24.11";
}
