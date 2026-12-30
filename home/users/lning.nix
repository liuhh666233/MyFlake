{ lib, pkgs, ... }:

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
      pkgs.fd
      pkgs.htop
      pkgs.jq
      pkgs.nodejs
      pkgs.pnpm
      pkgs.python3
      pkgs.ripgrep
      pkgs.tmux
    ];
    sessionVariables = {
      PNPM_HOME = "$HOME/.local/share/pnpm";
    };
    sessionPath = [
      "$HOME/.local/bin"
      "$HOME/.local/share/pnpm/bin"
      "$HOME/.local/share/pnpm"
    ];
  };

  programs.bash.enable = true;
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
