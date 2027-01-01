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

  watchdogPython = pkgs.python3.withPackages (p: [
    p.pyyaml
    p.click
  ]);

  homelabWatchdogScript = pkgs.writeScript "homelab-watchdog" ''
    #!${watchdogPython}/bin/python3
    from __future__ import annotations

    import json
    import re
    import socket
    import ssl
    import subprocess
    import urllib.error
    import urllib.request
    from pathlib import Path
    from typing import Any

    import yaml

    CONFIG_DIR = Path.home() / ".config" / "homelab-mcp"
    STATE_PATH = Path.home() / ".local" / "state" / "homelab-watchdog" / "state.json"
    NOTIFY_SCRIPT = Path("/home/lhh/github/The-One/.claude/skills/the-one/skills/telegram-notify/scripts/send_telegram_notify.py")
    PYTHON_BIN = "${watchdogPython}/bin/python3"


    def load_yaml(path: Path) -> dict[str, Any]:
        if not path.is_file():
            return {}
        data = yaml.safe_load(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}


    def check_nut(host: str, port: int, ups_name: str) -> dict[str, Any]:
        try:
            with socket.create_connection((host, port), timeout=3.0) as sock:
                sock.settimeout(3.0)
                sock.sendall(f"LIST VAR {ups_name}\n".encode("ascii"))
                chunks = []
                while True:
                    data = sock.recv(4096)
                    if not data:
                        break
                    chunks.append(data)
                    if b"END LIST VAR" in b"".join(chunks):
                        break
                try:
                    sock.sendall(b"LOGOUT\n")
                except OSError:
                    pass
        except OSError as exc:
            return {"ok": False, "status": "UNREACHABLE", "error": type(exc).__name__}

        raw = b"".join(chunks).decode("utf-8", errors="replace")
        vars_map: dict[str, str] = {}
        for line in raw.splitlines():
            m = re.match(r'^VAR\s+\S+\s+(\S+)\s+"(.*)"$', line.strip())
            if m:
                vars_map[m.group(1)] = m.group(2)
        if not vars_map:
            return {"ok": False, "status": "EMPTY"}
        status = vars_map.get("ups.status", "")
        return {
            "ok": "OL" in status.split(),
            "status": status,
            "battery_charge": vars_map.get("battery.charge"),
            "battery_runtime": vars_map.get("battery.runtime"),
        }


    def check_host(ip: str, tcp_port: int | None) -> bool:
        if tcp_port is not None:
            try:
                with socket.create_connection((ip, tcp_port), timeout=2.0):
                    return True
            except OSError:
                return False
        proc = subprocess.run(
            ["/run/current-system/sw/bin/ping", "-c", "1", "-W", "2", ip],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        return proc.returncode == 0


    def check_openclash_group(controller_url: str, secret: str, group: str = "ResExit-Auto") -> str | None:
        url = f"{controller_url.rstrip('/')}/proxies/{group}"
        headers = {"Authorization": f"Bearer {secret}"} if secret else {}
        req = urllib.request.Request(url, headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=5) as resp:
                body = json.loads(resp.read().decode("utf-8"))
                now = body.get("now")
                return str(now) if now else None
        except Exception:
            return None


    def probe_http(url: str) -> bool:
        ctx = ssl.create_default_context()
        req = urllib.request.Request(url, headers={"User-Agent": "homelab-watchdog/1.0"})
        try:
            with urllib.request.urlopen(req, timeout=8, context=ctx) as resp:
                return 200 <= resp.status < 400
        except urllib.error.HTTPError as exc:
            return 200 <= exc.code < 400
        except Exception:
            return False


    def notify(lines: list[str]) -> None:
        if not lines or not NOTIFY_SCRIPT.is_file():
            return
        msg = "\n".join(lines)
        subprocess.run(
            [PYTHON_BIN, str(NOTIFY_SCRIPT), "--title", "Homelab 监控", "--message", msg],
            capture_output=True,
            text=True,
            timeout=35,
            check=False,
        )


    def main() -> None:
        inv = load_yaml(CONFIG_DIR / "inventory.yaml")
        secrets = load_yaml(CONFIG_DIR / "secrets.yaml")
        nut_cfg = inv.get("nut") or {}
        oc_cfg = inv.get("openclash") or {}
        oc_secret = ((secrets.get("openclash") or {}).get("secret")) or ""

        core_names = {"openwrt", "nas-lan1", "pve", "ap"}
        hosts = [h for h in (inv.get("hosts") or []) if h.get("name") in core_names]

        ups_res = check_nut(
            str(nut_cfg.get("host", "192.168.31.137")),
            int(nut_cfg.get("port", 3493)),
            str(nut_cfg.get("ups_name", "ups0")),
        )
        host_ok = {h["name"]: check_host(str(h["ip"]), h.get("check_tcp_port")) for h in hosts}
        res_exit_now = check_openclash_group(
            str(oc_cfg.get("controller_url", "http://192.168.31.1:9090")),
            str(oc_secret),
            "ResExit-Auto",
        )
        probes = {
            "google": probe_http(str(oc_cfg.get("normal_probe_url", "https://www.google.com/generate_204"))),
            "ai": probe_http(str(oc_cfg.get("ai_probe_url", "https://ipwho.is/"))),
        }

        first_run = not STATE_PATH.is_file()
        prev: dict[str, Any] = {}
        if not first_run:
            try:
                prev = json.loads(STATE_PATH.read_text(encoding="utf-8"))
            except Exception:
                prev = {}
                first_run = True

        host_fails = dict(prev.get("host_fails") or {})
        host_alerted = dict(prev.get("host_alerted") or {})
        probe_fails = dict(prev.get("probe_fails") or {})
        probe_alerted = dict(prev.get("probe_alerted") or {})
        alerts: list[str] = []

        # 1. UPS (immediate edge trigger)
        prev_ups_ok = prev.get("ups_ok", True)
        if not first_run:
            if not ups_res["ok"] and prev_ups_ok:
                alerts.append(
                    f"⚠️ UPS 异常: status={ups_res['status']}, "
                    f"电量={ups_res.get('battery_charge')}%, "
                    f"续航={ups_res.get('battery_runtime')}s"
                )
            elif ups_res["ok"] and not prev_ups_ok:
                alerts.append(
                    f"✅ UPS 已恢复供电: status={ups_res['status']}, "
                    f"电量={ups_res.get('battery_charge')}%"
                )

        # 2. Core hosts (2 consecutive fails to alert)
        for name, ok in host_ok.items():
            if ok:
                host_fails[name] = 0
                if not first_run and host_alerted.get(name):
                    alerts.append(f"✅ 主机恢复: {name}")
                host_alerted[name] = False
            else:
                host_fails[name] = int(host_fails.get(name, 0)) + 1
                if not first_run and host_fails[name] >= 2 and not host_alerted.get(name):
                    alerts.append(f"⚠️ 主机连续 {host_fails[name]} 次离线: {name}")
                    host_alerted[name] = True

        # 3. OpenClash ResExit-Auto node switch
        prev_exit = prev.get("res_exit_now")
        if not first_run and res_exit_now and prev_exit and res_exit_now != prev_exit:
            alerts.append(f"🔀 ResExit-Auto 切换: {prev_exit} → {res_exit_now}")

        # 4. Exit probes (2 consecutive fails to alert)
        for pname, ok in probes.items():
            if ok:
                probe_fails[pname] = 0
                if not first_run and probe_alerted.get(pname):
                    alerts.append(f"✅ 出口探测恢复: {pname}")
                probe_alerted[pname] = False
            else:
                probe_fails[pname] = int(probe_fails.get(pname, 0)) + 1
                if not first_run and probe_fails[pname] >= 2 and not probe_alerted.get(pname):
                    alerts.append(f"⚠️ 出口探测连续 {probe_fails[pname]} 次失败: {pname}")
                    probe_alerted[pname] = True

        new_state = {
            "ups": ups_res,
            "ups_ok": ups_res["ok"],
            "hosts": host_ok,
            "host_fails": host_fails,
            "host_alerted": host_alerted,
            "res_exit_now": res_exit_now if res_exit_now is not None else prev_exit,
            "probes": probes,
            "probe_fails": probe_fails,
            "probe_alerted": probe_alerted,
        }
        STATE_PATH.parent.mkdir(parents=True, exist_ok=True)
        tmp = STATE_PATH.with_suffix(".tmp")
        tmp.write_text(json.dumps(new_state, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        tmp.replace(STATE_PATH)

        if alerts:
            notify(alerts)


    if __name__ == "__main__":
        main()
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

  systemd.user.services.homelab-watchdog = {
    Unit = {
      Description = "Edge-triggered homelab health watchdog (Telegram alerts)";
      After = [ "network-online.target" ];
    };
    Service = {
      Type = "oneshot";
      Environment = [
        "PATH=/run/current-system/sw/bin:/home/lhh/.nix-profile/bin"
      ];
      ExecStart = "${homelabWatchdogScript}";
    };
  };

  systemd.user.timers.homelab-watchdog = {
    Unit = {
      Description = "Run homelab watchdog every 5 minutes";
    };
    Timer = {
      OnBootSec = "2m";
      OnUnitActiveSec = "5m";
      Persistent = true;
    };
    Install = {
      WantedBy = [ "timers.target" ];
    };
  };
}
