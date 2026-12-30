{ lib, pkgs, pkgs-unstable, ... }:

let
  tailscale-user = pkgs.writeShellScriptBin "tailscale" ''
    for arg in "$@"; do
      case "$arg" in
        --socket|--socket=*) exec ${pkgs.tailscale}/bin/tailscale "$@" ;;
      esac
    done
    exec ${pkgs.tailscale}/bin/tailscale --socket="$HOME/.local/share/tailscale/tailscaled.sock" "$@"
  '';
in
{
  home = {
    username = "lning";
    homeDirectory = "/home/lning";
    stateVersion = "24.11";
    packages = [
      tailscale-user

      # 命令行工具
      pkgs.bat
      pkgs.bottom
      pkgs.btop
      pkgs.eza
      pkgs.fd
      pkgs.gh
      pkgs.git
      pkgs.htop
      pkgs.jq
      pkgs.lsof
      pkgs.nixfmt
      pkgs.p7zip
      pkgs.ripgrep
      pkgs.rsync
      pkgs.sqlite
      pkgs.tmux
      pkgs.tree
      pkgs.xh
      pkgs.zoxide
      pkgs-unstable.rtk

      # 开发与构建工具
      pkgs.black
      pkgs.cmake
      pkgs.gcc
      pkgs.gnumake
      pkgs.nodejs
      pkgs.pkg-config
      pkgs.pnpm
      pkgs.pre-commit
      pkgs.python3
      pkgs.rustup
      pkgs.uv
    ];
    sessionVariables = {
      PNPM_HOME = "$HOME/.local/share/pnpm";
    };
    sessionPath = [
      "$HOME/.local/bin"
      "$HOME/.local/share/pnpm/bin"
      "$HOME/.local/share/pnpm"
    ];
    file = {
      ".tmux.conf".text = ''
        set -g mouse on
      '';
      ".codex/AGENTS.md".source = ../agents/AGENTS.md;
      ".gemini/config/AGENTS.md".source = ../agents/AGENTS.md;
      ".config/opencode/AGENTS.md".source = ../agents/AGENTS.md;
      ".agents/skills/karpathy-guidelines/SKILL.md".source = ../agents/skills/karpathy-guidelines/SKILL.md;
      ".agents/skills/frontend-design/SKILL.md".source = ../agents/skills/frontend-design/SKILL.md;
    };
  };

  programs.bash.enable = true;
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };
  programs.fzf.enable = true;
  programs.home-manager.enable = true;

  systemd.user.startServices = "sd-switch";

  systemd.user.services.tailscaled = {
    Unit = {
      Description = "Tailscale node agent (userspace for lning)";
      After = [ "network-online.target" ];
    };
    Service = {
      Type = "notify";
      ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p %h/.local/share/tailscale/state";
      ExecStart = lib.concatStringsSep " " [
        "${pkgs.tailscale}/bin/tailscaled"
        "--tun=userspace-networking"
        "--statedir=%h/.local/share/tailscale/state"
        "--socket=%h/.local/share/tailscale/tailscaled.sock"
        "--port=0"
        "--socks5-server=127.0.0.1:1055"
        "--outbound-http-proxy-listen=127.0.0.1:1056"
      ];
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };
}
