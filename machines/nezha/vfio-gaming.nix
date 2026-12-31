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
      hooks.qemu."10-win-dnf-perf" = pkgs.writeShellScript "win-dnf-perf-hook" ''
        set -euo pipefail
        export PATH="${lib.makeBinPath [ pkgs.coreutils pkgs.gnused ]}:$PATH"

        DOMAIN="''${1:-}"
        EVENT="''${2:-}"
        PHASE="''${3:-}"

        [ "$DOMAIN" = "win-dnf" ] || exit 0

        VM_CPUS="2 3 4 5 6 7 10 11 12 13 14 15"
        HUGE_DIR="/sys/kernel/mm/hugepages/hugepages-2048kB"

        restore_cpu() {
          for c in $VM_CPUS; do
            gov="/sys/devices/system/cpu/cpu$c/cpufreq/scaling_governor"
            epp="/sys/devices/system/cpu/cpu$c/cpufreq/energy_performance_preference"
            [ -w "$gov" ] && echo powersave > "$gov" || true
            [ -w "$epp" ] && echo balance_performance > "$epp" || true
          done
        }

        if [ "$EVENT" = "prepare" ] && [ "$PHASE" = "begin" ]; then
          xml="$(cat)"
          mem_kib="$(printf '%s\n' "$xml" | sed -n "s|.*<memory[^>]*unit=['\"]KiB['\"][^>]*>\([0-9][0-9]*\)</memory>.*|\1|p" | sed -n '1p' || true)"
          [ -n "$mem_kib" ] || mem_kib=25165824
          pages=$((mem_kib / 2048))

          for c in $VM_CPUS; do
            gov="/sys/devices/system/cpu/cpu$c/cpufreq/scaling_governor"
            [ -w "$gov" ] && echo performance > "$gov" || true
          done

          if [ -w "$HUGE_DIR/nr_hugepages" ]; then
            allocated=0
            for _ in 1 2 3 4 5; do
              free_pages="$(cat "$HUGE_DIR/free_hugepages" 2>/dev/null || echo 0)"
              if [ "$free_pages" -ge "$pages" ]; then
                allocated=1
                break
              fi
              sync || true
              echo 3 > /proc/sys/vm/drop_caches || true
              [ -w /proc/sys/vm/compact_memory ] && echo 1 > /proc/sys/vm/compact_memory || true
              echo "$pages" > "$HUGE_DIR/nr_hugepages" || true
              sleep 0.5
              free_pages="$(cat "$HUGE_DIR/free_hugepages" 2>/dev/null || echo 0)"
              if [ "$free_pages" -ge "$pages" ]; then
                allocated=1
                break
              fi
            done
            if [ "$allocated" -ne 1 ]; then
              free_pages="$(cat "$HUGE_DIR/free_hugepages" 2>/dev/null || echo 0)"
              echo "win-dnf-perf-hook: failed to allocate $pages hugepages (free=$free_pages)" >&2
              echo 0 > "$HUGE_DIR/nr_hugepages" || true
              restore_cpu
              exit 1
            fi
          fi
        elif [ "$EVENT" = "release" ] && [ "$PHASE" = "end" ]; then
          [ -w "$HUGE_DIR/nr_hugepages" ] && echo 0 > "$HUGE_DIR/nr_hugepages" || true
          restore_cpu
        fi
      '';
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
