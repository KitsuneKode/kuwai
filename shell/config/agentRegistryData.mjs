export const AGENTS = [
  {
    "id": "codex", "name": "Codex", "product": "Codex", "short": "Codex",
    "aliases": ["openai", "codex-cli"], "drivers": ["codex"],
    "icon": "openai", "color": "#e8e8ea", "tile": ["#F4F4F5", "#0B0B0D"],
    "release": {"npm": "@openai/codex"},
    "commands": ["codex"], "processes": ["codex"],
    "homes": [".codex*"], "transcripts": ["sessions"], "skills": ["skills"],
    "versions": {
      "label": "Older Codex versions", "root": ".codex/packages/app-server-daemon/releases", "kind": "dir",
      "match": "^(\\d+\\.\\d+\\.\\d+)(?:-.+)?$", "current": {"link": ".codex/packages/app-server-daemon/current"}
    },
    "caches": [".codex/cache/remote_plugin_catalog", ".codex/.tmp/marketplaces/marketplace-backup-*", ".codex/.tmp/plugins-backup-*", ".t3/caches/npm/%40openai%2Fcodex/_cacache"]
  },
  {
    "id": "claude", "name": "Claude", "product": "Claude Code", "short": "Claude",
    "aliases": ["claude-code", "claudecode", "claudeagent"], "drivers": ["claudeAgent"],
    "icon": "claude", "marks": {"claude-code": "claudecode"}, "color": "#d97757", "tile": ["#D97757", "#FFFFFF"],
    "release": {"npm": "@anthropic-ai/claude-code", "native": "update"},
    "commands": ["claude"], "processes": ["claude"],
    "homes": [".claude*"], "transcripts": ["projects"], "skills": ["skills"],
    "versions": {
      "label": "Older Claude Code versions", "root": ".local/share/claude/versions", "kind": "file",
      "match": "^(\\d+\\.\\d+\\.\\d+)$", "current": {"command": "claude"}
    },
    "caches": [".cache/claude-cli-nodejs"]
  },
  {
    "id": "grok", "name": "Grok", "product": "Grok Build", "short": "Grok",
    "aliases": ["grok-build", "grok-cli"], "drivers": ["grok"],
    "icon": "grok", "color": "#b8b8bc", "tile": ["#0B0B0D", "#FFFFFF"],
    "release": {"npm": "@xai-official/grok", "native": "update"},
    "commands": ["grok"], "processes": ["grok", "agent-host"],
    "homes": [".grok*"], "transcripts": [], "skills": [],
    "versions": {
      "label": "Older Grok Build versions", "root": ".grok/downloads", "kind": "file",
      "match": "^(?:agent-host|grok)-(\\d+\\.\\d+\\.\\d+)-linux-.+$", "current": {"link": ".grok/bin/agent-host"}, "references": [".grok/channel-switch.json"]
    },
    "caches": [".grok*/marketplace-cache", ".t3/caches/npm/%40xai-official%2Fgrok/_cacache"]
  },
  {
    "id": "cursor", "name": "Cursor", "product": "Cursor", "short": "Cursor",
    "aliases": ["cursor-agent", "cursor-cli"], "drivers": ["cursor"],
    "icon": "cursor", "color": "#8b8b8b", "tile": ["#141416", "#FFFFFF"],
    "release": {"url": "https://cursor.com/install", "native": "update", "pattern": "https://downloads[.]cursor[.]com/lab/([0-9.]+)-"},
    "commands": ["cursor-agent", "cursor"], "processes": ["cursor", "cursor-agent"],
    "homes": [".cursor"], "transcripts": [], "skills": ["skills"],
    "versions": {
      "label": "Older Cursor agent versions", "root": ".local/share/cursor-agent/versions", "kind": "dir",
      "match": "^(\\d{4}\\.\\d{2}\\.\\d{2})-.+$", "current": {"command": "cursor-agent"}
    },
    "caches": [".cache/cursor-compile-cache", ".config/Cursor/CachedData", ".config/Cursor/logs"]
  },
  {
    "id": "opencode", "name": "OpenCode", "product": "OpenCode", "short": "OpenCode",
    "aliases": ["opencode-beta"], "drivers": ["opencode"],
    "icon": "opencode", "color": "#5b9bbd", "tile": ["#141416", "#FFFFFF"],
    "release": {"npm": "opencode-ai", "native": "upgrade"},
    "commands": ["opencode"], "processes": ["opencode"],
    "homes": [".local/share/opencode"], "transcripts": [], "skills": [],
    "caches": [".cache/opencode", ".local/share/opencode/log", ".t3/caches/npm/%40opencode%2Fcli/_cacache"]
  },
  {
    "id": "antigravity", "name": "Antigravity", "product": "Antigravity", "short": "Agy",
    "aliases": ["agy", "antigravity-cli", "antigravity-acp"], "drivers": ["antigravity"],
    "icon": "antigravity", "color": "#8c7bd1", "tile": ["#F4F4F5", "#3B6FF5"],
    "release": {"url": "https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_amd64.json", "native": "update"},
    "commands": ["agy", "antigravity"], "processes": ["agy", "antigravity"],
    "homes": [".gemini/antigravity-cli"], "transcripts": [], "skills": [],
    "versions": {
      "label": "Older Antigravity versions", "root": ".local/bin", "kind": "file",
      "match": "^agy\\.(\\d+)\\.old$", "current": {"command": "agy", "beside": true}
    },
    "caches": [".cache/antigravity"]
  },
  {
    "id": "pi", "name": "Pi", "product": "Pi", "short": "Pi",
    "aliases": [], "drivers": ["pi"],
    "icon": "pi", "color": "#4d9f8a", "tile": ["#141416", "#FFFFFF"],
    "release": {"npm": "@earendil-works/pi-coding-agent"},
    "commands": ["pi"], "processes": ["pi"],
    "homes": [".pi"], "transcripts": [], "skills": []
  },
  {
    "id": "muse", "name": "Muse", "product": "Muse Code", "short": "Muse",
    "aliases": ["muse-code"], "drivers": ["muse"],
    "icon": "", "color": "#0866ff", "tile": [],
    "release": {"url": "https://api.meta.ai/muse-code/channels/muse-stable", "native": "launcher"},
    "commands": ["muse"], "processes": ["muse"],
    "homes": [".local/share/muse"], "transcripts": [], "skills": [],
    "versions": {
      "label": "Older Muse Code versions", "root": ".local/bin", "kind": "file",
      "match": "^muse-bin-(\\d+\\.\\d+\\.\\d+(?:-.+)?)$", "current": {"pointer": ".local/bin/.muse-version"}
    }
  },
  {
    "id": "kiro", "name": "Kiro", "product": "Kiro", "short": "Kiro",
    "aliases": ["kiro-cli"], "drivers": ["kiro"],
    "icon": "kiro", "color": "#9046ff", "tile": ["#9046FF", "#FFFFFF"],
    "release": {"url": "https://prod.download.cli.kiro.dev/stable/latest/manifest.json", "native": "update"},
    "commands": ["kiro-cli", "kiro"], "processes": ["kiro", "kiro-cli"],
    "homes": [".kiro*"], "transcripts": [], "skills": []
  },
  {
    "id": "devin", "name": "Devin", "product": "Devin", "short": "Devin",
    "aliases": ["devin-cli"], "drivers": ["devin"],
    "icon": "devin", "color": "#38bdf8", "tile": ["#12203A", "#FFFFFF"],
    "release": {"url": "https://static.devin.ai/cli/current/manifest.json", "native": "update"},
    "commands": ["devin"], "processes": ["devin"],
    "homes": [".local/share/devin"], "transcripts": [], "skills": [],
    "versions": {
      "label": "Older Devin versions", "root": ".local/share/devin/cli/_versions", "kind": "dir",
      "match": "^(\\d+\\.\\d+\\.\\d+)$", "current": {"link": ".local/share/devin/cli/_versions/current"}
    },
    "caches": [".cache/devin/cli", ".local/share/devin/cli/logs"]
  },
  {
    "id": "fx", "name": "fx", "product": "fx", "short": "fx",
    "aliases": [], "drivers": ["fx"],
    "icon": "fx", "color": "", "tile": ["#0B0B0D", "#FFFFFF"],
    "release": {"url": "https://releases.fx.sh/latest.txt", "native": "upgrade"},
    "commands": ["fx"], "processes": ["fx"],
    "homes": [".fx"], "transcripts": [], "skills": [],
    "caches": [".fx/file-index"]
  },
  {
    "id": "droid", "name": "Factory", "product": "Factory Droid", "short": "Factory",
    "aliases": ["factory", "factorydroid", "factory-droid"], "drivers": ["droid", "factory"],
    "icon": "factorydroid", "color": "", "tile": ["#141416", "#FFFFFF"],
    "release": {"url": "https://app.factory.ai/cli", "native": "update", "pattern": "^VER=\"([0-9.]+)\""},
    "commands": ["droid"], "processes": ["droid"],
    "homes": [".factory"], "transcripts": [], "skills": [],
    "caches": [".factory/logs"]
  },
  {
    "id": "gemini", "name": "Gemini", "product": "Gemini", "short": "Gemini",
    "aliases": ["gemini-cli", "googlegemini"], "drivers": ["gemini"],
    "icon": "googlegemini", "color": "#7aa2f7", "tile": ["#F4F4F5", "#6E5BD3"],
    "release": {"npm": "@google/gemini-cli"},
    "commands": ["gemini"], "processes": ["gemini"],
    "homes": [".gemini"], "transcripts": [], "skills": []
  },
  {
    "id": "copilot", "name": "Copilot", "product": "GitHub Copilot", "short": "Copilot",
    "aliases": ["github-copilot", "copilot-cli"], "drivers": ["copilot"],
    "icon": "", "color": "", "tile": [],
    "release": {"npm": "@github/copilot", "native": "update"},
    "commands": ["copilot"], "processes": ["copilot"],
    "homes": [".copilot"], "transcripts": [], "skills": []
  },
  {
    "id": "amp", "name": "Amp", "product": "Amp", "short": "Amp",
    "aliases": [], "drivers": ["amp"],
    "icon": "amp", "color": "", "tile": ["#141416", "#FFFFFF"],
    "release": {"npm": "@ampcode/cli"},
    "commands": ["amp"], "processes": ["amp"],
    "homes": [".amp"], "transcripts": [], "skills": []
  },
  {
    "id": "goose", "name": "Goose", "product": "Goose", "short": "Goose",
    "aliases": [], "drivers": ["goose"],
    "icon": "goose", "color": "", "tile": ["#141416", "#FFFFFF"],
    "release": {"url": "https://api.github.com/repos/aaif-goose/goose/releases/latest", "native": "update"},
    "commands": ["goose"], "processes": ["goose"],
    "homes": [".local/share/goose"], "transcripts": [], "skills": []
  },
  {
    "id": "kimi", "name": "Kimi", "product": "Kimi", "short": "Kimi",
    "aliases": ["kimi-cli"], "drivers": ["kimi"],
    "icon": "kimi", "color": "#6d8cff", "tile": ["#141416", "#FFFFFF"],
    "release": {"url": "https://pypi.org/pypi/kimi-cli/json"},
    "commands": ["kimi"], "processes": ["kimi"],
    "homes": [".kimi"], "transcripts": [], "skills": []
  },
  {
    "id": "qwen", "name": "Qwen", "product": "Qwen Code", "short": "Qwen",
    "aliases": ["qwen-code"], "drivers": ["qwen"],
    "icon": "qwen", "color": "#7f6cf0", "tile": ["#5B45E0", "#FFFFFF"],
    "release": {"npm": "@qwen-code/qwen-code"},
    "commands": ["qwen"], "processes": ["qwen"],
    "homes": [".qwen"], "transcripts": [], "skills": []
  },
  {
    "id": "vibe", "name": "Vibe", "product": "Mistral Vibe", "short": "Vibe",
    "aliases": ["mistralvibe", "mistral-vibe"], "drivers": ["vibe"],
    "icon": "mistralvibe", "color": "", "tile": ["#FA520F", "#FFFFFF"],
    "release": {"url": "https://pypi.org/pypi/mistral-vibe/json"},
    "commands": ["vibe"], "processes": ["vibe"],
    "homes": [".vibe"], "transcripts": [], "skills": []
  },
  {
    "id": "junie", "name": "Junie", "product": "Junie", "short": "Junie",
    "aliases": [], "drivers": ["junie"],
    "icon": "junie", "color": "", "tile": ["#141416", "#FFFFFF"],
    "release": {"npm": "@jetbrains/junie-cli"},
    "commands": ["junie"], "processes": ["junie"],
    "homes": [".junie"], "transcripts": [], "skills": []
  },
  {
    "id": "kilo", "name": "Kilo", "product": "Kilo Code", "short": "Kilo",
    "aliases": ["kilo-code", "kilocode"], "drivers": ["kilo"],
    "icon": "kilo", "color": "", "tile": ["#141416", "#FFFFFF"],
    "release": {"npm": "@kilocode/cli"},
    "commands": ["kilo"], "processes": ["kilo"],
    "homes": [".kilocode"], "transcripts": [], "skills": []
  },
  {
    "id": "auggie", "name": "Auggie", "product": "Auggie", "short": "Auggie",
    "aliases": ["augment"], "drivers": ["auggie"],
    "icon": "auggie", "color": "", "tile": ["#141416", "#FFFFFF"],
    "release": {"npm": "@augmentcode/auggie"},
    "commands": ["auggie"], "processes": ["auggie"],
    "homes": [".augment"], "transcripts": [], "skills": []
  },
  {
    "id": "aider", "name": "Aider", "product": "Aider", "short": "Aider",
    "aliases": [], "drivers": ["aider"],
    "icon": "", "color": "", "tile": [],
    "release": {"url": "https://pypi.org/pypi/aider-chat/json"},
    "commands": ["aider"], "processes": ["aider"],
    "homes": [".aider"], "transcripts": [], "skills": []
  },
  {
    "id": "crush", "name": "Crush", "product": "Crush", "short": "Crush",
    "aliases": [], "drivers": ["crush"],
    "icon": "", "color": "", "tile": [],
    "release": {"url": "https://api.github.com/repos/charmbracelet/crush/releases/latest"},
    "commands": ["crush"], "processes": ["crush"],
    "homes": [".local/share/crush"], "transcripts": [], "skills": []
  }
];
