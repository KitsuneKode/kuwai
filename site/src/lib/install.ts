export const FINGERPRINT = "7C78 CB85 5D50 4BDF 3E9B 74AF F150 E88B 5072 0270";
export const CLONE = "git clone https://github.com/KitsuneKode/kuwai.git ~/Projects/kuwai";
export const LOOK = `${CLONE} && ~/Projects/kuwai/bin/kuwai-setup --verify-only`;
export const PREVIEW = "~/Projects/kuwai/bin/kuwai-setup --preview --deps";
export const INSTALL = "~/Projects/kuwai/bin/kuwai-setup --deps";
export const REMOVE = "~/.local/share/kuwai/install.sh --uninstall";
export const REMOVE_DRY = `${REMOVE} --dry-run`;

export const SPONSOR_CONFIRMED = false;
export const SPONSOR_URL = "https://github.com/sponsors/KitsuneKode";
export const TIP_URL = "https://buymeacoffee.com/kitsunekode";
