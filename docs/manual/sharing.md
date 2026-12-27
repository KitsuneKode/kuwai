# Send and receive files

Send a file, a picture or some text to your phone, or to someone beside you. It goes straight across your own Wi-Fi. There is no account, and nothing is uploaded.

## Share Wi-Fi

Press **Super+A**, search for **hotspot** or **Wi-Fi** and open **Wi-Fi**. You can also open **Controls** and choose the arrow on the Wi-Fi tile.

- **Share Wi-Fi** shows a code for the current personal network. On iPhone, scan it with Camera and tap Join. Anyone with the code can recover the password. Keep it off shared screens.
- **Hide code** or Escape clears the code. It also disappears after one minute, when you leave the panel or when kuwai detects a lock, recording or screen share. A photo of it still works while the password stays the same.
- **Refresh connection** checks the band, signal and hotspot state. A signal reading describes this computer. It cannot diagnose a phone’s sign-in failure.
- **Advanced** opens the connection editor for hidden networks and work or campus sign-in. If the graphical editor is missing, kuwai opens NetworkManager’s terminal editor. A campus network may require a certificate and instructions from its administrator.

If a phone keeps retrying, cancel the loop. Check the exact network name, restart only the phone and test a different trusted network. If only your home network fails, check its device restrictions. A QR code avoids typing errors but cannot override router settings.

## Join a work or hidden network

Choose the network in Wi-Fi, or choose **Hidden network** and enter its exact name. For a hidden network, select **Home** for WPA2 or WPA3, **Work** for 802.1X or **Open** only if the network has no encryption.

For work or school, get the sign-in server name from your organization. Choose **PEAP** for MSCHAPv2 or **TTLS** for PAP. Enter your username and the full server name, then your password. kuwai requires both a matching certificate name and a trusted certificate chain. Use **Advanced** for a private certificate authority, client certificate or another method. If you can’t verify the server name, stop and ask IT.

**Remember this network** is on when you start. kuwai saves the connection only after it works, so a mistyped password is never kept. Turn it off on a shared computer, and the sign-in is gone after you disconnect. If the computer won’t save it, kuwai says so and you stay connected.

## Start a hotspot without dropping work

**Hotspot → Start** appears only with an active IPv4 uplink and a second, idle Wi-Fi radio that supports sharing. A single radio stays reserved for normal use, even on Ethernet. Hardware testing is still pending.

Each start creates a new protected network. Choose **Share Wi-Fi** to show its join code. Closing the panel hides the code and leaves the hotspot running. **Stop hotspot → Stop** disconnects its clients and ends the temporary network. A saved home network remains untouched.

These controls need NetworkManager and Python GObject bindings. QR codes need qrencode. NetworkManager uses dnsmasq for internet sharing. The standalone iwd picker keeps its existing behavior. Device support, network policy or a VPN may limit sharing.

## Choose a transfer network

If **Next network** appears, choose the network your phone is on before selecting **Trust once**. For example, choose the hotspot if the phone joined your computer directly. Switching networks asks for consent again. If the connection changes during a transfer, start over. On a failed send, **Other ways to send** takes the selection back to the transfer choices. Nothing is sent automatically.

## Drop it on the island

1. Drag a file, a picture, selected text or a link to the island. It opens.
2. Drop it on one of these:

| Drop it on | What happens |
| --- | --- |
| **Keep here** | It waits on the shelf until you need it. Drag it out again later |
| **My phone** | It goes to the phone you paired |
| **Someone nearby** | They scan a code and get it in their browser, with no app |
| **Copy text** | The words in a picture or PDF go to your clipboard |

You can also right-click a local file in Search and choose **Send to phone…**. Check the file and choose a destination. This leaves other files on the shelf alone.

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

The browser warns that it doesn't know this computer's certificate. Compare the fingerprint before you go on. If your browser won't show it, use the separate LocalSend desktop app or a cable. The built-in LocalSend connection sends to a phone. It cannot receive from one.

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
