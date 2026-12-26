// @ts-check

/** @typedef {{ label: string, words: string, asks: string[], go: string[] }} Place */
/** @type {{ id: string, label: string, glyph: string, places: Place[] }[]} */
const panels = [
    { id: "@controls", label: "Controls", glyph: "sliders-horizontal", places: [
        { label: "Wi-Fi", words: "wifi wi-fi internet network wireless connection hotspot", asks: ["wifi", "wi-fi", "network", "ethernet", "wifi password", "wi-fi password", "connect to the internet"], go: ["controls", "wifi"] },
        { label: "VPN", words: "vpn tailscale tunnel network", asks: [], go: ["controls", "vpn"] },
        { label: "Bluetooth", words: "bluetooth pair pairing connect wireless device headphones earbuds controller", asks: ["pair headphones", "add a bluetooth device"], go: ["controls", "bluetooth"] },
        { label: "Printers", words: "printer print queue scanner", asks: ["add a printer"], go: ["controls", "printers"] },
        { label: "Brightness", words: "brightness brighter darker screen display backlight", asks: ["screen brightness"], go: ["controls", ""] },
        { label: "Night Shift", words: "night shift light warmth warm blue filter eyes temperature colour", asks: ["blue light", "night light", "night mode"], go: ["controls", ""] },
        { label: "Display mode and HDR", words: "hdr colour accurate movie game display mode", asks: [], go: ["controls", ""] },
        { label: "Do Not Disturb", words: "do not disturb dnd focus silence mute quiet notifications", asks: ["focus mode", "do not disturb", "mute notifications", "silence notifications", "turn off notifications"], go: ["controls", ""] },
        { label: "Volume and outputs", words: "volume louder quieter mute sound output speaker headphones", asks: ["mute", "sound output", "loud", "quiet sound"], go: ["controls", "sound"] },
        { label: "Microphone", words: "microphone mic input volume mute gain level", asks: ["mic volume", "microphone"], go: ["controls", "sound"] },
    ] },
    { id: "@power", label: "Power menu", glyph: "power", places: [
        { label: "Lock, sleep, restart, shut down", words: "power off turn shutdown shut down restart reboot sleep suspend log out sign lock", asks: ["shut down", "shutdown", "power off", "turn off", "restart", "reboot", "log out", "sign out"], go: ["power"] },
        { label: "Stop charging at 80%", words: "battery charge charging limit health care 80", asks: ["charge limit", "battery health", "stop charging"], go: ["power"] },
    ] },
    { id: "@theme", label: "Themes", glyph: "palette", places: [
        { label: "Theme and accent color", words: "theme colour accent look skin", asks: ["change theme", "accent color"], go: ["theme", "themes"] },
        { label: "Wallpaper", words: "wallpaper background desktop picture", asks: ["change background", "desktop background", "change wallpaper"], go: ["theme", "wallpapers"] },
    ] },
    { id: "@launcher", label: "Launcher", glyph: "magnifying-glass", places: [
        { label: "Install and remove apps", words: "install uninstall remove app package software store", asks: ["uninstall apps", "delete an app", "remove an app"], go: ["launcher", "+ "] },
        { label: "Emoji and symbols", words: "emoji emojis smiley symbol character", asks: ["emoji"], go: ["launcher", ":"] },
    ] },
    { id: "@cleanup", label: "Cleanup", glyph: "broom", places: [
        { label: "Free up space", words: "disk space storage full clean cleanup cache free delete", asks: ["trash", "clean up", "free space", "disk space", "disk is full", "storage"], go: ["cleanup"] },
    ] },
    { id: "@commands", label: "Voice commands", glyph: "microphone", places: [
        { label: "What you can say", words: "voice command speech say speak", asks: ["say a command", "voice commands"], go: ["commands"] },
    ] },
    { id: "@clipboard", label: "Clipboard", glyph: "clipboard-text", places: [
        { label: "Clipboard history", words: "clipboard history clear copied paste pins", asks: ["clear clipboard", "clear clipboard history", "clipboard history"], go: ["clipboard"] },
    ] },
    { id: "@calendar", label: "Calendar", glyph: "alarm", places: [
        { label: "Alarms and timers", words: "alarm timer ring countdown", asks: ["set an alarm"], go: ["calendar", "alarms"] },
    ] },
];

export const sections = panels.map(p => ({ id: p.id, label: p.label, glyph: p.glyph, keys: "", elsewhere: true }));
export const rows = panels.map(p => p.places.map(r => ({ page: p.id, key: "", label: r.label, detail: "", group: "", words: r.words, asks: r.asks, go: r.go })))
    .reduce((all, some) => all.concat(some), []);
