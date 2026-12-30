{ pkgs, ... }:

let
  mealTrackerMaintenance = pkgs.writeShellScript "meal-energy-tracker-maintenance" ''
    set -eu
    TOKEN_FILE="$HOME/.config/meal-energy-tracker/access-token"
    if [ ! -s "$TOKEN_FILE" ]; then
      printf 'Missing maintenance access token file: %s\n' "$TOKEN_FILE" >&2
      exit 1
    fi
    TOKEN=$(cat "$TOKEN_FILE")
    exec env \
      MEAL_TRACKER_DATA_DIR=/data/lhh/meal-energy-tracker/data \
      MEAL_TRACKER_ACCESS_TOKEN="$TOKEN" \
      nix develop --no-write-lock-file --command \
        python -m app.cli maintenance run \
          --base-url http://127.0.0.1:8000 \
          --output /data/lhh/meal-energy-tracker/data/reports \
          --source /data/lhh/meal-energy-tracker/data \
          --destination /data/lhh/meal-energy-tracker/backups/latest
  '';
in
{
  home.packages = with pkgs; [
    cmake
    gcc
    gnumake
    pkg-config
    powertop
  ];

  home.file = {
    ".tmux.conf".text = ''
      set -g mouse on
    '';
    ".codex/AGENTS.md".source = ../agents/AGENTS.md;
    ".gemini/config/AGENTS.md".source = ../agents/AGENTS.md;
    ".config/opencode/AGENTS.md".source = ../agents/AGENTS.md;
    ".agents/skills/karpathy-guidelines/SKILL.md".source = ../agents/skills/karpathy-guidelines/SKILL.md;
    ".agents/skills/frontend-design/SKILL.md".source = ../agents/skills/frontend-design/SKILL.md;
  };

  systemd.user.services.meal-energy-tracker = {
    Unit = {
      Description = "Meal Energy Tracker LAN service";
      After = [ "network-online.target" ];
    };
    Service = {
      WorkingDirectory = "/home/lhh/github/meal-energy-tracker";
      Environment = [
        "MEAL_TRACKER_DATA_DIR=/data/lhh/meal-energy-tracker/data"
        "MEAL_TRACKER_PORT=8000"
        "PATH=/run/current-system/sw/bin:/home/lhh/.nix-profile/bin"
      ];
      ExecStart = "/home/lhh/github/meal-energy-tracker/scripts/serve-lan.sh";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };

  systemd.user.services.meal-energy-tracker-backup = {
    Unit = {
      Description = "Meal Energy Tracker daily report and backup";
      After = [ "meal-energy-tracker.service" ];
    };
    Service = {
      Type = "oneshot";
      WorkingDirectory = "/home/lhh/github/meal-energy-tracker";
      Environment = [
        "PATH=/run/current-system/sw/bin:/home/lhh/.nix-profile/bin"
      ];
      ExecStart = "${mealTrackerMaintenance}";
    };
  };

  systemd.user.timers.meal-energy-tracker-backup = {
    Unit = {
      Description = "Run Meal Energy Tracker maintenance daily at 23:30";
    };
    Timer = {
      OnCalendar = "*-*-* 23:30:00";
      Persistent = true;
    };
    Install = {
      WantedBy = [ "timers.target" ];
    };
  };
}
