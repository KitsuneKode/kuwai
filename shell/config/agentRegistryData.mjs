export const AGENTS = [
  {
    "id": "codex", "name": "Codex", "product": "Codex", "short": "Codex",
    "aliases": ["openai", "codex-cli"], "drivers": ["codex"],
    "icon": "openai", "color": "#e8e8ea", "tile": ["#F4F4F5", "#0B0B0D"],
    "hook": {"answers": true, "file": "hooks.json", "homes": [".codex", ".codex_*"], "shape": "groups", "says": "Finished, needs you",
             "events": ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd", "PermissionRequest", "Interrupt"], "then": "Codex runs a new hook only after you trust it: open Codex and enter /hooks.",
             "gap": "Codex has no event for a turn that fails."},
    "release": {"npm": "@openai/codex"},
    "install": {"script": "https://chatgpt.com/codex/install.sh", "shell": "sh"},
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
    "hook": {"answers": true, "file": "settings.json", "homes": [".claude", ".claude_*"], "shape": "groups", "says": "Finished, needs you, failed",
             "events": ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd", "PermissionRequest", "Notification", "StopFailure", "Interrupt"]},
    "release": {"npm": "@anthropic-ai/claude-code", "native": "update"},
    "install": {"script": "https://claude.ai/install.sh", "shell": "bash"},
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
    "hook": {"noAnswer": "Grok Build lets others say no, not yes.", "file": "hooks/kuwai.json", "homes": [".grok", ".grok_*"], "shape": "groups", "own": true, "says": "Finished, needs you, failed",
             "events": ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd", "Notification", "StopFailure", "StopCancelled"]},
    "release": {"npm": "@xai-official/grok", "native": "update"},
    "install": {"script": "https://x.ai/cli/unified/install.sh", "shell": "bash"},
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
    "hook": {"noAnswer": "Cursor doesn't tell kuwai when it asks you.", "file": "hooks.json", "homes": [".cursor"], "shape": "flat", "says": "Finished, failed",
             "events": ["sessionStart", "beforeSubmitPrompt", "preToolUse", "postToolUse", "stop", "sessionEnd"],
             "gap": "Cursor has no event for a question or an approval."},
    "release": {"url": "https://cursor.com/install", "native": "update", "pattern": "https://downloads[.]cursor[.]com/lab/([0-9.]+)-"},
    "install": {"script": "https://cursor.com/install", "shell": "bash"},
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
    "hook": {"answers": true, "file": "plugins/kuwai.js", "homes": [".config/opencode"], "shape": "source", "source": "opencode.js", "own": true, "says": "Finished, needs you, failed"},
    "release": {"npm": "opencode-ai", "native": "upgrade"},
    "install": {"script": "https://opencode.ai/v2/install", "shell": "bash"},
    "commands": ["opencode"], "processes": ["opencode"],
    "homes": [".local/share/opencode"], "transcripts": [], "skills": [],
    "caches": [".cache/opencode", ".local/share/opencode/log", ".t3/caches/npm/%40opencode%2Fcli/_cacache"]
  },
  {
    "id": "antigravity", "name": "Antigravity", "product": "Antigravity", "short": "Agy",
    "aliases": ["agy", "antigravity-cli", "antigravity-acp"], "drivers": ["antigravity"],
    "icon": "antigravity", "color": "#8c7bd1", "tile": ["#F4F4F5", "#3B6FF5"],
    "hook": {"noAnswer": "Antigravity doesn't tell kuwai when it asks you.", "file": "hooks.json", "homes": [".gemini/config"], "shape": "named", "says": "Finished, failed",
             "events": ["PreInvocation", "PostToolUse", "Stop"], "grouped": ["PostToolUse"],
             "gap": "Antigravity has no event for a question or an approval."},
    "release": {"url": "https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_amd64.json", "native": "update"},
    "install": {"script": "https://antigravity.google/cli/install.sh", "shell": "bash"},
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
    "hook": {"noAnswer": "Pi doesn't ask before it acts.", "file": "extensions/kuwai.ts", "homes": [".pi/agent"], "shape": "source", "source": "pi.ts", "own": true, "says": "Finished, failed",
             "gap": "Pi doesn't ask before it acts, so there is nothing to report."},
    "release": {"npm": "@earendil-works/pi-coding-agent"},
    "install": {"script": "https://pi.dev/install.sh", "shell": "sh"},
    "commands": ["pi"], "processes": ["pi"],
    "homes": [".pi"], "transcripts": [], "skills": []
  },
  {
    "id": "muse", "name": "Muse", "product": "Muse Code", "short": "Muse",
    "aliases": ["muse-code"], "drivers": ["muse"],
    "icon": "", "color": "#0866ff", "tile": [],
    "hookGap": "No documented hook was found for Muse Code.",
    "release": {"url": "https://api.meta.ai/muse-code/channels/muse-stable", "native": "launcher"},
    "install": {"script": "https://dev.meta.ai/install.sh", "shell": "bash"},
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
    "hook": {"answers": true, "file": "hooks/kuwai.json", "homes": [".kiro"], "shape": "kiro", "own": true, "says": "Finished, needs you",
             "events": ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd", "PermissionRequest"],
             "gap": "Kiro has no event for a turn that fails. Its command line needs version 3.4 or newer."},
    "release": {"url": "https://prod.download.cli.kiro.dev/stable/latest/manifest.json", "native": "update"},
    "install": {"script": "https://cli.kiro.dev/install", "shell": "bash"},
    "commands": ["kiro-cli", "kiro"], "processes": ["kiro", "kiro-cli"],
    "homes": [".kiro*"], "transcripts": [], "skills": []
  },
  {
    "id": "devin", "name": "Devin", "product": "Devin", "short": "Devin",
    "aliases": ["devin-cli"], "drivers": ["devin"],
    "icon": "devin", "color": "#38bdf8", "tile": ["#12203A", "#FFFFFF"],
    "hook": {"answers": true, "file": "config.json", "homes": [".config/devin"], "shape": "groups", "says": "Finished, needs you",
             "events": ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop", "SessionEnd", "PermissionRequest", "Notification"],
             "gap": "Devin has no event for a turn that fails."},
    "release": {"url": "https://static.devin.ai/cli/current/manifest.json", "native": "update"},
    "install": {"script": "https://cli.devin.ai/install.sh", "shell": "bash"},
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
    "hookGap": "fx documents no hook for what it is doing.",
    "release": {"url": "https://releases.fx.sh/latest.txt", "native": "upgrade"},
    "install": {"script": "https://fx.sh/setup.sh", "shell": "bash"},
    "commands": ["fx"], "processes": ["fx"],
    "homes": [".fx"], "transcripts": [], "skills": [],
    "caches": [".fx/file-index"]
  },
  {
    "id": "droid", "name": "Factory", "product": "Factory Droid", "short": "Factory",
    "aliases": ["factory", "factorydroid", "factory-droid"], "drivers": ["droid", "factory"],
    "icon": "factorydroid", "color": "", "tile": ["#141416", "#FFFFFF"],
    "hook": {"noAnswer": "Droid has no way to be answered from outside.", "file": "settings.json", "beside": "hooks.json", "homes": [".factory"], "shape": "groups", "says": "Finished, needs you",
             "events": ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd", "Notification"],
             "gap": "Factory Droid has no event for a turn that fails."},
    "release": {"url": "https://app.factory.ai/cli", "native": "update", "pattern": "^VER=\"([0-9.]+)\""},
    "install": {"script": "https://app.factory.ai/cli", "shell": "sh"},
    "commands": ["droid"], "processes": ["droid"],
    "homes": [".factory"], "transcripts": [], "skills": [],
    "caches": [".factory/logs"]
  },
  {
    "id": "gemini", "name": "Gemini", "product": "Gemini", "short": "Gemini",
    "aliases": ["gemini-cli", "googlegemini"], "drivers": ["gemini"],
    "icon": "googlegemini", "color": "#7aa2f7", "tile": ["#F4F4F5", "#6E5BD3"],
    "hook": {"noAnswer": "Gemini CLI has no way to be answered from outside.", "file": "settings.json", "homes": [".gemini"], "shape": "groups", "says": "Finished, needs you",
             "events": ["BeforeAgent", "AfterTool", "AfterAgent", "Notification", "SessionEnd"],
             "gap": "Gemini has no event for a turn that fails."},
    "release": {"npm": "@google/gemini-cli"},
    "install": {"npm": "@google/gemini-cli"},
    "commands": ["gemini"], "processes": ["gemini"],
    "homes": [".gemini"], "transcripts": [], "skills": []
  },
  {
    "id": "copilot", "name": "Copilot", "product": "GitHub Copilot", "short": "Copilot",
    "aliases": ["github-copilot", "copilot-cli"], "drivers": ["copilot"],
    "icon": "", "color": "", "tile": [],
    "hook": {"noAnswer": "Copilot would skip your own rules on a yes from outside.", "file": "hooks/kuwai.json", "homes": [".copilot"], "shape": "copilot", "own": true, "says": "Finished, needs you, failed",
             "events": ["userPromptSubmitted", "postToolUse", "agentStop", "errorOccurred", "notification", "sessionEnd"]},
    "release": {"npm": "@github/copilot", "native": "update"},
    "install": {"script": "https://gh.io/copilot-install", "shell": "bash"},
    "commands": ["copilot"], "processes": ["copilot"],
    "homes": [".copilot"], "transcripts": [], "skills": []
  },
  {
    "id": "amp", "name": "Amp", "product": "Amp", "short": "Amp",
    "aliases": [], "drivers": ["amp"],
    "icon": "amp", "color": "", "tile": ["#141416", "#FFFFFF"],
    "hook": {"noAnswer": "Amp doesn't tell kuwai when it asks you.", "file": "plugins/kuwai.ts", "homes": [".config/amp"], "shape": "source", "source": "amp.ts", "own": true, "says": "Finished, failed",
             "gap": "Amp's plugins aren't told about a question or an approval."},
    "release": {"npm": "@ampcode/cli"},
    "install": {"script": "https://ampcode.com/install.sh", "shell": "bash"},
    "commands": ["amp"], "processes": ["amp"],
    "homes": [".amp"], "transcripts": [], "skills": []
  },
  {
    "id": "goose", "name": "Goose", "product": "Goose", "short": "Goose",
    "aliases": [], "drivers": ["goose"],
    "icon": "goose", "color": "", "tile": ["#141416", "#FFFFFF"],
    "hookGap": "No documented hook was found for Goose.",
    "release": {"url": "https://api.github.com/repos/aaif-goose/goose/releases/latest", "native": "update"},
    "install": {"script": "https://github.com/aaif-goose/goose/releases/download/stable/download_cli.sh", "shell": "bash"},
    "commands": ["goose"], "processes": ["goose"],
    "homes": [".local/share/goose"], "transcripts": [], "skills": []
  },
  {
    "id": "kimi", "name": "Kimi", "product": "Kimi", "short": "Kimi",
    "aliases": ["kimi-cli"], "drivers": ["kimi"],
    "icon": "kimi", "color": "#6d8cff", "tile": ["#141416", "#FFFFFF"],
    "hook": {"noAnswer": "Kimi lets others say no, not yes.", "file": "config.toml", "homes": [".kimi"], "shape": "toml", "says": "Finished, needs you, failed",
             "events": ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd", "Notification", "StopFailure"]},
    "release": {"url": "https://pypi.org/pypi/kimi-cli/json"},
    "install": {"script": "https://code.kimi.com/kimi-code/install.sh", "shell": "bash"},
    "commands": ["kimi"], "processes": ["kimi"],
    "homes": [".kimi"], "transcripts": [], "skills": []
  },
  {
    "id": "qwen", "name": "Qwen", "product": "Qwen Code", "short": "Qwen",
    "aliases": ["qwen-code"], "drivers": ["qwen"],
    "icon": "qwen", "color": "#7f6cf0", "tile": ["#5B45E0", "#FFFFFF"],
    "hook": {"answers": true, "file": "settings.json", "homes": [".qwen"], "shape": "groups", "says": "Finished, needs you, failed",
             "events": ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd", "PermissionRequest", "Notification", "StopFailure"]},
    "release": {"npm": "@qwen-code/qwen-code"},
    "install": {"npm": "@qwen-code/qwen-code"},
    "commands": ["qwen"], "processes": ["qwen"],
    "homes": [".qwen"], "transcripts": [], "skills": []
  },
  {
    "id": "vibe", "name": "Vibe", "product": "Mistral Vibe", "short": "Vibe",
    "aliases": ["mistralvibe", "mistral-vibe"], "drivers": ["vibe"],
    "icon": "mistralvibe", "color": "", "tile": ["#FA520F", "#FFFFFF"],
    "hookGap": "No documented hook was found for Vibe.",
    "release": {"url": "https://pypi.org/pypi/mistral-vibe/json"},
    "install": {"script": "https://mistral.ai/vibe/install.sh", "shell": "bash"},
    "commands": ["vibe"], "processes": ["vibe"],
    "homes": [".vibe"], "transcripts": [], "skills": []
  },
  {
    "id": "junie", "name": "Junie", "product": "Junie", "short": "Junie",
    "aliases": [], "drivers": ["junie"],
    "icon": "junie", "color": "", "tile": ["#141416", "#FFFFFF"],
    "hookGap": "No documented hook was found for Junie.",
    "release": {"npm": "@jetbrains/junie-cli"},
    "install": {"script": "https://junie.jetbrains.com/install.sh", "shell": "bash"},
    "commands": ["junie"], "processes": ["junie"],
    "homes": [".junie"], "transcripts": [], "skills": []
  },
  {
    "id": "kilo", "name": "Kilo", "product": "Kilo Code", "short": "Kilo",
    "aliases": ["kilo-code", "kilocode"], "drivers": ["kilo"],
    "icon": "kilo", "color": "", "tile": ["#141416", "#FFFFFF"],
    "hookGap": "No documented hook was found for Kilo.",
    "release": {"npm": "@kilocode/cli"},
    "install": {"script": "https://kilo.ai/cli/install", "shell": "bash"},
    "commands": ["kilo"], "processes": ["kilo"],
    "homes": [".kilocode"], "transcripts": [], "skills": []
  },
  {
    "id": "auggie", "name": "Auggie", "product": "Auggie", "short": "Auggie",
    "aliases": ["augment"], "drivers": ["auggie"],
    "icon": "auggie", "color": "", "tile": ["#141416", "#FFFFFF"],
    "hook": {"noAnswer": "Auggie lets others say no, not yes.", "file": "settings.json", "homes": [".augment"], "shape": "groups", "says": "Finished, failed",
             "events": ["PromptSubmit", "PostToolUse", "Stop", "SessionEnd"],
             "gap": "Auggie's notices don't say when it is waiting for you."},
    "release": {"npm": "@augmentcode/auggie"},
    "install": {"npm": "@augmentcode/auggie"},
    "commands": ["auggie"], "processes": ["auggie"],
    "homes": [".augment"], "transcripts": [], "skills": []
  },
  {
    "id": "aider", "name": "Aider", "product": "Aider", "short": "Aider",
    "aliases": [], "drivers": ["aider"],
    "icon": "", "color": "", "tile": [],
    "hookGap": "Aider can only run a command when it waits for you, and that command isn't told which session.",
    "release": {"url": "https://pypi.org/pypi/aider-chat/json"},
    "install": {"script": "https://aider.chat/install.sh", "shell": "sh"},
    "commands": ["aider"], "processes": ["aider"],
    "homes": [".aider"], "transcripts": [], "skills": []
  },
  {
    "id": "crush", "name": "Crush", "product": "Crush", "short": "Crush",
    "aliases": [], "drivers": ["crush"],
    "icon": "", "color": "", "tile": [],
    "hookGap": "No documented hook was found for Crush.",
    "release": {"url": "https://api.github.com/repos/charmbracelet/crush/releases/latest"},
    "install": {"npm": "@charmland/crush"},
    "commands": ["crush"], "processes": ["crush"],
    "homes": [".local/share/crush"], "transcripts": [], "skills": []
  }
];
