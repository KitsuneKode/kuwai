import type { APIRoute } from "astro";
import { groupDocs, loadDocs } from "../lib/docs";
import { coming, released, version } from "../lib/facts";
import { REPO } from "../lib/install";
import { SITE } from "../lib/schema";

const pages = [
  ["/", "Home", "What kuwai is, a small pretend desktop to try, the hardware it has run on, and how to install it."],
  ["/install/", "Install, step by step", "Six steps on Arch Linux, and the way back after each."],
  ["/compare/", "kuwai and other desktops", "Omarchy, Dux (DankMaterialShell), Noctalia, Caelestia and end-4: what each does better, and when to choose it."],
  ["/agents/", "Answer coding agents from the notch", "Allow or deny a Claude Code or Codex command without going to its terminal. With a script that works on any Linux desktop."],
  ["/screen-sharing/", "Hide private windows while sharing", "The Hyprland rule that turns a window black for everyone else, and what it doesn't cover."],
  ["/island/", "The island", "The notch at the top of the screen: what it shows and how it behaves."],
  ["/extending/", "Extending kuwai", "Search providers, capsules, themes and JSON panels of your own."],
  ["/changelog/", "Changelog", "Every release, newest first."],
  ["/free/", "Why it is free", "The licence, and how to help."],
];

export const GET: APIRoute = () => {
  const lines = [
    "# kuwai",
    "",
    "> kuwai is a free Hyprland desktop for Arch Linux, built with Quickshell by one person. A notch at the top of the screen shows what needs you, and lets you answer coding agents from any window.",
    "",
    `- Newest release: ${version}, ${released}. Licence: GPL-3.0-or-later. Source: ${REPO}`,
    "- Needs: Arch Linux with systemd, Hyprland 0.57 or newer, Git, Python and GnuPG.",
    "- Tested every day on one laptop with Intel and NVIDIA graphics and a second screen. AMD graphics, ARM and touchscreens haven't been tried on real machines.",
    "- On plain Arch Linux it adds a session at login and leaves ~/.config/hypr alone. On Omarchy it takes over the shell and the shortcuts.",
    `- Answering an agent from the notch: Claude Code and Codex in kitty through kirX, and agents in T3 Code with a token that may answer.${coming("Answer your agents from any terminal") ? ` Not in ${version} yet, coming in the next release:` : ""} Claude Code, Codex, Qwen Code, Kiro, Devin and OpenCode in any terminal, once you turn it on.`,
    "- No telemetry and no account. Clipboard history, the GitHub and Gmail feeds and the local assistant are off until you turn them on.",
    "",
    "## Pages",
    ...pages.map(([path, title, about]) => `- [${title}](${SITE}${path}): ${about}`),
    ...groupDocs(loadDocs()).flatMap(({ section, items }) => ["", `## Manual: ${section}`, ...items.map((d) => `- [${d.title}](${SITE}/docs/${d.slug}.md): ${d.about}`)]),
    "",
    "## Optional",
    `- [The whole manual in one file](${SITE}/docs/llms-full.txt)`,
    `- [Release feed](${SITE}/feed.xml)`,
    "",
  ];
  return new Response(lines.join("\n"), { headers: { "Content-Type": "text/plain; charset=utf-8" } });
};
