{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.nezha.vfio;
  vfioIds = [
    "10de:1c03" # NVIDIA GeForce GTX 1060 6GB (IOMMU Group 16, 2b:00.0)
    "10de:10f1" # NVIDIA GP106 HD Audio (IOMMU Group 16, 2b:00.1)
    "1022:149c" # AMD Matisse USB 3.0 Host Controller (IOMMU Group 20, 2d:00.3)
  ];
in
{
  options.nezha.vfio.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Bind GTX 1060 (Group 16) and Matisse USB 3.0 (Group 20) to vfio-pci for Windows gaming VM.";
  };

  config = {
    boot = lib.mkMerge [
      {
        kernelParams = [
          "amd_iommu=on"
          "iommu=pt"
        ];
        extraModprobeConfig = ''
          options kvm ignore_msrs=1 report_ignored_msrs=0
        '';
      }
      (lib.mkIf cfg.enable {
        initrd.kernelModules = [
          "vfio_pci"
          "vfio"
          "vfio_iommu_type1"
        ];
        kernelParams = [
          "vfio-pci.ids=${lib.concatStringsSep "," vfioIds}"
          "video=efifb:off"
          "video=vesafb:off"
        ];
        blacklistedKernelModules = [
          "nouveau"
          "nvidia"
          "nvidia_drm"
          "nvidia_modeset"
        ];
        extraModprobeConfig = ''
          softdep nouveau pre: vfio-pci
          softdep xhci_pci pre: vfio-pci
        '';
      })
    ];

    # Emergency systemd-boot entry with local GTX 1060 display output restored
    # in case SSH is ever unreachable.
    specialisation.no-vfio.configuration = {
      system.nixos.tags = [ "no-vfio" ];
      nezha.vfio.enable = lib.mkForce false;
    };

    virtualisation.libvirtd = {
      enable = true;
      allowedBridges = [
        "virbr0"
        "br0"
      ];
      onBoot = "ignore";
      onShutdown = "shutdown";
      qemu = {
        package = pkgs.qemu_kvm;
        runAsRoot = true;
        swtpm.enable = true;
      };
    };

    users.users.lhh.extraGroups = [
      "libvirtd"
      "kvm"
    ];

    environment.systemPackages = with pkgs; [
      qemu_kvm
      virtio-win
    ];

    systemd.tmpfiles.rules = [
      "d /data/vms 0755 lhh users -"
      "d /data/vms/isos 0755 lhh users -"
    ];

    # Place NM bridge profiles in /etc/NetworkManager/system-connections (mode 0600 copy)
    # so they exist BEFORE NetworkManager.service starts and prevent NM from
    # auto-activating a conflicting default wired profile on enp42s0.
    environment.etc = {
      "NetworkManager/system-connections/br0.nmconnection" = {
        mode = "0600";
        text = ''
          [connection]
          id=br0
          uuid=11111111-2222-4333-8444-555555555501
          type=bridge
          interface-name=br0
          autoconnect=true
          autoconnect-slaves=1

          [ethernet]
          cloned-mac-address=D8:BB:C1:A0:CF:58

          [bridge]
          stp=false

          [ipv4]
          method=auto

          [ipv6]
          method=auto
        '';
      };
      "NetworkManager/system-connections/br0-slave-enp42s0.nmconnection" = {
        mode = "0600";
        text = ''
          [connection]
          id=br0-slave-enp42s0
          uuid=11111111-2222-4333-8444-555555555502
          type=ethernet
          interface-name=enp42s0
          master=br0
          slave-type=bridge
          autoconnect=true
          autoconnect-priority=100
        '';
      };
    };
  };
}
