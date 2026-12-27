# Notifications

## Surfaces

| Surface | When | Dismiss |
| --- | --- | --- |
| **Island peek** | Calls, critical alerts and system warnings | **Swipe up**, `×`, or Open |
| **Toast** (top-right) | Normal/low alerts (or **Both** in settings) | **Swipe right/up**, right-click, or `×` |
| **Notification Centre** (`Super+N`) | Grouped history, search, inline Reply | `Delete` dismisses a row (`Ctrl+Z` undoes) |

In **One place**, a message with Reply usually appears in the corner. If allowed over a full-screen window, it appears in the notch. **Both** still lets you choose a second copy.

An alert stays where it first appeared. If that screen goes dark or disconnects, the alert moves to an awake screen and stays there. Open Reply again to continue an unfinished draft. Drafts stay in memory only.

## Privacy (sensitive apps and screen sharing)

**`Settings → Notifications → Hide sensitive message text`** is on by default:

- For chat apps (WhatsApp/ZapZap, Telegram, Signal, Discord, Slack, Element, Messenger, Beeper), the app name and sender stay visible while the message body is hidden on toasts, notch peeks, and the lock screen.
- Selecting the row inside the Notification Centre or tapping the peek reveals the body.
- **While sharing your screen**, all non-critical bodies stay hidden everywhere, and normal alerts are muted until screen sharing ends. Hyprland covers notifications and the island in supported captures ([Sharing your screen](security.md#sharing-your-screen)).
- Critical and warning alerts are never redacted.

## Do Not Disturb and Focus

- Toggle Do Not Disturb with **`Super+Alt+N`**, `kuwai notifs dnd`, the moon control in Controls, or right-clicking/holding the island bell.
- **Quiet hours** (Settings → Notifications) turn it on by themselves at night and off in the morning, also while the screen is locked. Turn it off by hand and it stays off until the next night.
- `kuwai notifs dnd-off` clears both Focus/DND and any stuck screen-share mute.
- Only **critical** notifications break through Do Not Disturb.

## Calls

An incoming call gets its own card in the island: who is calling, their picture if the app sends one, and round buttons for what the app offers: **Decline**, **Answer**, or **Mute** for a phone paired with KDE Connect. When the app offers nothing, **Open** takes you to it. The **×** hides the card and leaves the call ringing.

The card stays until the app says the call is over, two minutes at most. Do Not Disturb and screen sharing hold it back, and your settings for games and fullscreen apply. kuwai plays no ringtone of its own.

This needs a notification from the app. When Telegram Desktop or Teams for Linux rings in its own window without a notification, answer there. kuwai can’t reliably distinguish that window from a chat without reading its contents.

## GitHub and Gmail feeds

They are **off by default**. Turn them on during install (`--feeds`) or later with `kuwai collect feeds on`.

- **GitHub:** polls notifications through your existing `gh` CLI login using `If-Modified-Since` (unchanged polls do not consume rate-limit quota). Review requests, mentions, assignments, and failed CI peek from the notch; comments toast; bots stay quiet in the centre unless a check fails.
- **Gmail:** connects over IMAP IDLE (push, no polling) for unread, important Primary mail. Run `kuwai feeds gmail-setup` to store your Gmail address and app password in the system keyring (`secret-tool`). Remove it with `kuwai feeds gmail-forget`.
- **Answer a mail:** **Reply** goes to the sender. When the mail went to several people there is also **Reply to all**, with their names (`Ctrl+Shift+R` in the notification center, `Ctrl+Shift+Enter` while reading in the island). You can't add a file there: if your reply says one is attached, kuwai holds it once and tells you.
- Settings live in `~/.config/kuwai/feeds.json` (read on each cycle without restarting):

```json
{
  "gmail": "user@example.com",
  "gmailQuery": "is:unread is:important category:primary",
  "github": {
    "enabled": true,
    "mute": ["someorg/*"],
    "quiet": ["owner/repo"],
    "bots": "quiet"
  }
}
```

Check feed health with `kuwai feeds status` and follow logs with `kuwai feeds logs`.

## Troubleshooting

- Run `kuwai doctor` to verify `org.freedesktop.Notifications` is owned by `qs` (not `dunst` or empty) and that DND is off.
- If a chat app such as ZapZap stops notifying after a shell crash or outage, run `kuwai restart` and then restart the app.
- Send yourself a test: `notify-send "Hello"`.
