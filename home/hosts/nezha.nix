{ pkgs, ... }:

let
  financePython = pkgs.python3.withPackages (p: with p; [
    beautifulsoup4
    lxml
    openpyxl
  ]);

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

  accountingMonthlyScript = pkgs.writeShellScript "accounting-monthly" ''
    set -u
    PY="${financePython}/bin/python3"
    SELF="/home/lhh/github/The-One/.the-one/research/personal-finance-tools/scripts"
    DB="/data/lhh/accounting/ledger.db"
    OUT_DIR="/data/lhh/accounting"
    export HOME="/home/lhh"
    LOG="/tmp/the-one-monthly-chain.log"

    OUT=$("$PY" "$SELF/pipeline_imap.py" --db "$DB" 2>&1)
    CODE=$?
    echo "$OUT"
    if [ "$CODE" -ne 0 ]; then
      exit "$CODE"
    fi

    if echo "$OUT" | grep -q "新增 0 期"; then
      "$PY" "$SELF/snapshot_assets.py" --db "$DB" >>"$LOG" 2>&1 || true
      "$PY" "$SELF/build_dashboard.py" >>"$LOG" 2>&1 || true
      echo "$(date '+%F %T') 无新账单，已刷新快照与看板"
      exit 0
    fi

    "$PY" "$SELF/merge_ledger.py" --db "$DB" >>"$LOG" 2>&1 || true
    "$PY" "$SELF/backfill_type.py" --db "$DB" >>"$LOG" 2>&1 || true
    "$PY" "$SELF/classify_income.py" --db "$DB" >>"$LOG" 2>&1 || true
    "$PY" "$SELF/analyze_ledger.py" --db "$DB" --out "$OUT_DIR" >>"$LOG" 2>&1 || true
    "$PY" "$SELF/refresh_subscriptions.py" --db "$DB" >>"$LOG" 2>&1 || true
    "$PY" "$SELF/refresh_claims.py" --db "$DB" >>"$LOG" 2>&1 || true
    "$PY" "$SELF/prepare_icost_import.py" --db "$DB" --out "$OUT_DIR" >>"$LOG" 2>&1 || true
    "$PY" "$SELF/snapshot_assets.py" --db "$DB" >>"$LOG" 2>&1 || true
    "$PY" "$SELF/build_dashboard.py" >>"$LOG" 2>&1 || true

    MSG=$(printf "信用卡账单(IMAP) %s\n%s" "$(date '+%F %H:%M')" "$OUT")
    echo "$MSG" | "$PY" "$SELF/send_telegram.py" >/dev/null 2>&1 || true
    exit 0
  '';
  reportViewerScript = pkgs.writeShellScript "the-one-report-viewer" ''
    set -eu
    exec nix develop /home/lhh/github/The-One --no-write-lock-file --command \
      python .the-one/scripts/report_viewer/serve.py --host 0.0.0.0 --port 8765 --root /home/lhh/github/The-One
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

  systemd.user.services.accounting-dashboard = {
    Unit = {
      Description = "Personal accounting dashboard static HTTP server";
      After = [ "network-online.target" ];
    };
    Service = {
      ExecStart = "${pkgs.python3}/bin/python3 -m http.server 8898 --bind 0.0.0.0 --directory /data/lhh/accounting";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };

  systemd.user.services.accounting-backup = {
    Unit = {
      Description = "Daily SQLite backup of personal ledger.db";
    };
    Service = {
      Type = "oneshot";
      Environment = [
        "LEDGER_BACKUP_DIR=/data/lhh/accounting-backup"
        "PATH=/run/current-system/sw/bin:/home/lhh/.nix-profile/bin"
      ];
      ExecStart = "${pkgs.bash}/bin/bash /home/lhh/github/The-One/.the-one/research/personal-finance-tools/scripts/backup_ledger.sh";
    };
  };

  systemd.user.timers.accounting-backup = {
    Unit = {
      Description = "Run personal ledger.db backup daily at 03:10";
    };
    Timer = {
      OnCalendar = "*-*-* 03:10:00";
      Persistent = true;
    };
    Install = {
      WantedBy = [ "timers.target" ];
    };
  };

  systemd.user.services.accounting-monthly = {
    Unit = {
      Description = "Daily 163 IMAP bill fetch and accounting dashboard refresh";
      After = [ "network-online.target" ];
    };
    Service = {
      Type = "oneshot";
      Environment = [
        "PATH=/run/current-system/sw/bin:/home/lhh/.nix-profile/bin"
      ];
      ExecStart = "${accountingMonthlyScript}";
    };
  };

  systemd.user.timers.accounting-monthly = {
    Unit = {
      Description = "Run 163 IMAP bill fetch and dashboard refresh daily at 14:00";
    };
    Timer = {
      OnCalendar = "*-*-* 14:00:00";
      Persistent = true;
    };
    Install = {
      WantedBy = [ "timers.target" ];
    };
  };

  systemd.user.services.the-one-report-viewer = {
    Unit = {
      Description = "The One report viewer and scheduler";
      After = [ "network-online.target" ];
    };
    Service = {
      WorkingDirectory = "/home/lhh/github/The-One";
      Environment = [
        "PATH=/run/current-system/sw/bin:/home/lhh/.nix-profile/bin"
      ];
      ExecStart = "${reportViewerScript}";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };
}
