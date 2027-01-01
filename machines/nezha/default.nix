{ pkgs, ... }:

let
  nasCifsOptions = [
    "credentials=/etc/nixos/nas-smb-credentials"
    "uid=1000"
    "gid=100"
    "file_mode=0600"
    "dir_mode=0700"
    "iocharset=utf8"
    "vers=3.0"
    "x-systemd.automount"
    "noauto"
    "x-systemd.idle-timeout=60"
    "x-systemd.device-timeout=5s"
    "x-systemd.mount-timeout=5s"
    "_netdev"
    "nofail"
  ];
in
{
  imports = [ ./hardware-configuration.nix ./vfio-gaming.nix ];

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
    firewall.allowedTCPPorts = [ 8000 8090 8765 8898 8989 ];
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
    port = 41641;
    openFirewall = true;
    useRoutingFeatures = "server";
  };

  services.iperf3 = {
    enable = true;
    port = 5201;
    openFirewall = true;
  };

  services.librespeed = {
    enable = true;
    downloadIPDB = false;
    frontend = {
      enable = true;
      useNginx = false;
      contactEmail = "lhh@nezha.lan";
      pageTitle = "Nezha 2.5G Speedtest";
      servers = [
        {
          name = "Nezha 2.5GbE";
          server = "//192.168.31.139:8989";
          dlURL = "backend/garbage";
          ulURL = "backend/empty";
          pingURL = "backend/empty";
          getIpURL = "backend/getIP";
        }
      ];
    };
    settings = {
      bind_address = "0.0.0.0";
      listen_port = 8989;
    };
  };

  services.beszel.hub = {
    enable = true;
    host = "0.0.0.0";
    port = 8090;
  };

  services.beszel.agent = {
    enable = true;
    openFirewall = false;
    smartmon.enable = true;
    environment = {
      LISTEN = "127.0.0.1:45876";
      EXTRA_FILESYSTEMS = "/data";
    };
    environmentFile = "/etc/beszel/agent.env";
  };

  systemd.tmpfiles.rules = [
    "d /data/lhh 0700 lhh users -"
    "d /data/lning 0700 lning users -"
    "d /data/shared 2775 root users -"
    "d /mnt/nas 0700 lhh users -"
  ];

  fileSystems."/mnt/nas/Data" = {
    device = "//nas-lan1.lan/Data";
    fsType = "cifs";
    options = nasCifsOptions;
  };

  fileSystems."/mnt/nas/personal_folder" = {
    device = "//nas-lan1.lan/personal_folder";
    fsType = "cifs";
    options = nasCifsOptions;
  };

  powerManagement.cpuFreqGovernor = "powersave";
  zramSwap.enable = true;

  programs.fish.enable = true;
  programs.nix-ld.enable = true;

  users.users.lhh = {
    isNormalUser = true;
    uid = 1000;
    home = "/home/lhh";
    linger = true;
    extraGroups = [ "wheel" "networkmanager" ];
    shell = pkgs.fish;
    openssh.authorizedKeys.keys = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCvkJHx/BMm+HOW9+ObsqNiM+EanYdefw3a1jRJIcM6+6EC9aKe7H9Vc2SikBwwtsVt93kJDGqJg36qsPSNeMKogx/zRvS9qaqfd4hmRhVvioI4EhHWTcGtVfcGyIq1R1XMqp1W0l1KHgtYsuQ8s8cHelmKaQqoxrg8ga1wKyIORMBsq8RAcwQUWgrNOmezWSAvACxseGEiyfcFWgV5S7FYZXZXahp3swbnb7i7XFfAsd4RSEW+ZKUDvOrrnXkxeafqdPkUMzffPtOPWFQb8bsicjHcHlnWgCeEC+PqP1ckyjzV0Sleec6WrsvWSUOrF2doeha3012LcOYHQ7ymrPzXqZaEyQZbjeBKrCk70TWxJNBFFKJ/SeR3Ko0oplmYWdG/zZ+JllieNmRTbHsvNUsD0XmHYxvVfSXwv7fkIYqlRmqHrE3jwFmbAfBhL/kW/0t6kCjus9qT4urkSuvo14zqnqLLWjaiHw8Yld38qw+JpvjPFNNjEcEj1qzqOrqQChEPDo3NR97IcfZGDt6JVg43q7h1ZcKInEoQiSCqK/k0N5iQMeXxdHmSjkrwyxvA88F/5kSdiNv9SZ200k6NGCvA2F/6NEZBMONiepZ5zYKSI3jG5LEYqWsL/p+24DeaFyqLnNVTA5jlNyUU3iqZQ0tJLISbnMUc6iNtOkW9GLlT9w== liuxiaobo666233@gmail.com"
    ];
  };

  users.users.lning = {
    isNormalUser = true;
    home = "/home/lning";
    linger = true;
    extraGroups = [ "networkmanager" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH8sbhXGQsyI/GvdV8ddcxM/YjeuiDhf4pYN68xLhch5 baining4411@gmail.com"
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
    (callPackage ../../pkgs/herdr-core.nix { })
    cifs-utils
    curl
    dnsutils
    efibootmgr
    ethtool
    git
    iperf3
    mtr
    net-tools
    netcat
    nmap
    nvme-cli
    parted
    pciutils
    smartmontools
    socat
    tcpdump
    traceroute
    usbutils
    vim
    wget
    whois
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
