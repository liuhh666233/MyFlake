{ pkgs, ... }:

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
}
