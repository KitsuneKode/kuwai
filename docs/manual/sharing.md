# Send and receive files

Send a file, a picture or some text to your phone, or to someone beside you. It goes straight across your own Wi-Fi. There is no account, and nothing is uploaded.

## Drop it on the island

1. Drag a file, a picture, selected text or a link to the island. It opens.
2. Drop it on one of these:

| Drop it on | What happens |
| --- | --- |
| **Keep here** | It waits on the shelf until you need it. Drag it out again later |
| **My phone** | It goes to the phone you paired |
| **Someone nearby** | They scan a code and get it in their browser, with no app |
| **Copy text** | The words in a picture or PDF go to your clipboard |

No mouse needed: press `Super+A` and type **Send to phone** or **Send newest screenshot**.

## Pair your phone

You do this once. The phone needs the free [LocalSend](https://localsend.org) app, on iPhone or Android.

1. Put the phone and the computer on the same private Wi-Fi.
2. Open LocalSend on the phone, with encryption on.
3. Send something to **My phone** and follow the steps.
4. Compare the fingerprint the computer shows with the one on the phone. If they differ, stop.

kuwai remembers this phone and refuses another one pretending to be it. For a new phone, choose **Phone controls → Forget phone** first.

## Get a file from a phone

Press `Super+A` and type **Receive from phone**. Scan the code, choose the file on the phone, then check the name and size on the computer and accept. It lands in `~/Downloads/kuwai`. Nothing opens by itself, and nothing is overwritten.

The browser warns that it doesn't know this computer's certificate. Compare the fingerprint before you go on. If your browser won't show it, use LocalSend or a cable.

## If it doesn't work

- **The phone isn't found.** Guest and office Wi-Fi often stop devices from seeing each other. Try your own hotspot.
- **LocalSend doesn't answer.** Keep it open on the phone while you send.
- **The shelf disappears.** It hides, and stops what it was sending, while the screen is locked, shared or recorded.
- **It says something isn't set up.** Install what it uses: `sudo pacman -S --needed python-aiohttp qrencode`.
- **It's too big.** One transfer takes up to 250 MB and 20 files. Use a cable for more.

## Battery, ringing and replies

With an Android phone and KDE Connect, **Phone controls** also shows the phone's battery, rings it and sends your clipboard when you ask. Install `kdeconnect` and pair the phone there first.

## What it can't do

kuwai uses LocalSend or your browser for iPhone transfers. [Owly](https://github.com/t4t5/owly) can use AirDrop on Linux with compatible hardware. Most Intel cards in its test list need exclusive use of the radio, so the usual Wi-Fi connection drops during a transfer. An iPhone also keeps its messages and notifications to itself. [What each phone allows, with sources](../design/SHARING.md)
