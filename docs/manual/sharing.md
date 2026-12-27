# Send and receive files

Send a file, a picture or some text to your phone, or to someone beside you. It goes straight across your own Wi-Fi. You only need the same private network. No account is needed.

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

If **Next network** appears, choose the network your phone is on before selecting **Trust once**. For example, choose the hotspot if the phone joined your computer directly. Switching networks asks for consent again. If the connection changes during a transfer, start over. On a failed send, **Other ways to send** takes the selection back to the transfer choices.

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

## Receive from an iPhone or Android phone

Install [LocalSend](https://localsend.org) on the phone. Allow local network access, keep encryption on and leave the app open. Close any separate copy of LocalSend running on the computer.

1. Press **Super+A** and choose **Receive from phone**. Pick the right network and **Trust once**. The computer is visible as **kuwai** for ten minutes or until you accept a transfer. You can close the panel.
2. On iPhone, select photos or files, tap **Share** and choose **LocalSend**. On Android, choose LocalSend from the share menu. Select **kuwai**. If it is missing, open LocalSend and select the items there.
3. Click **Review** in the notch. Check the sender, address, number of files and size before **Accept**. A stranger can choose any name. If you weren’t expecting it, choose **Refuse**. The computer stays ready for your own phone.

Files go to **Downloads → kuwai**. A repeated name gets a number. Choose **Show in folder** to find them. Links and the words on their lines go to [Buckets](buckets.md). Choose **Change bucket** to move them or **Save full text** to include other lines. For text without links, choose **Copy**, **Save to bucket** or **Done**. Pictures, including HEIC photos, need **Save to bucket** too. If every file is a small .txt file with links, you can remove the Downloads copies from the receipt after the links are saved. A web link also offers **Open**. Nothing opens by itself.

**Always ready on this Wi-Fi** is optional. Use it only on a private network you trust. It isn’t offered on Wi-Fi without a password, where anyone could set up a network with the same name. It makes the computer available again on that saved Wi-Fi connection while you are using it. **Phone controls → More → Turn off always ready** removes this permission for all networks. Only phones you remembered can ask to send this way. For any other phone, open **Receive from phone** first. The choice to accept files automatically is separate.

## Pair and send

Send a photo from your phone and accept it on the computer. Check that it is the photo you just chose. Edit the suggested name if needed and select **Remember this phone**. You can remember up to four phones. Every new transfer still asks permission.

If another device tried to send at the same moment, kuwai says so and doesn’t offer to remember. Check what arrived and send again. A stranger can use the same name. Don’t remember a sender if you’re unsure. If you remember the wrong phone, it could get files you later choose to send to that name. **Details** shows the address and certificate fingerprint when available. If remembering is unavailable, open **Phone controls → Pair a phone** and enter the address in LocalSend. Only continue if you can compare the whole certificate fingerprint independently.

- **Send to phone** shows what you’re sending. Choose a phone by name or **Someone nearby**. With one remembered phone, press Enter to send. Without a selection, choose **Newest screenshot** or **Receive**.
- Drop files on **My phone**, or use **Send newest screenshot** or **Send clipboard to phone** in the launcher. On a network marked always ready, these can send immediately to your only paired phone. Otherwise check the network or pick the phone when asked. Keep LocalSend open and accept there.
- If a phone moved, leave the panel open while kuwai looks for its certificate. A new address is fine. A different certificate needs a new check.
- In **Phone controls**, select one phone (look under **More** for additional phones) to **Forget phone** or **Accept automatically**. This last choice skips the prompt for that phone’s verified certificate. It starts off. Select **Ask every time** to turn it off again.

On Wi-Fi marked **Always ready**, your remembered phones can recognize this computer across sends. If LocalSend offers a favorite for that sender, only enable Quick Save for favorites you trust. **Phone controls → More → New identity** changes how all your phones recognize the computer. When sending to the computer, choose the current nearby **kuwai** entry. The receive window uses a temporary identity so other people cannot track the computer.

You can send up to 200 nonempty files at once, each separately. Keep at least 128 MiB free beyond their combined size. A text selection or link can be up to 64 KiB. For a large batch, use LocalSend.

Click the progress ring to check or cancel. You can also search for **Cancel phone transfer**. Closing the panel leaves a transfer running. Locking, recording or sharing the screen hides details and closes unanswered invitations. A transfer already accepted continues. After cancellation or a shell restart, completed files stay and unfinished files disappear. Send the missing items again.

## Share through a browser

**Someone nearby** sends to a browser. **Receive by QR** takes one file from a browser. Scan the one-use code and compare the page’s certificate fingerprint with the one on the computer before trusting it. If the browser won’t show the fingerprint, stop and use a verified connection or a cable.

Check who is asking and approve on the computer. Tap each Save link on the phone. A browser needs enough memory for the downloads. **Sent** means the computer wrote the response. Check that the phone saved each file.

## If it doesn’t work

- **The phone isn’t found.** Check whether guest isolation or a VPN separates the devices. LocalSend needs incoming TCP and UDP on port 53317. kuwai changes firewall rules only when you ask.
- **Your firewall blocks the phone.** On a password-protected Wi-Fi network you trust, check the address range shown, then choose **Allow on this network** and approve the password request. Canceling leaves the receiver listening. Allowing connections doesn’t accept a transfer.
- **Take permission back.** While connected, choose **Phone controls → More → Block again** for that address range. The rule applies to the Wi-Fi adapter with ufw or the network zone with firewalld. Another network using the same range can match too. Block it again before leaving if you don’t want that. A firewalld rule also expires when the firewall restarts.
- **LocalSend doesn’t answer.** Keep it in front on the phone and check that encryption is on. Restart the receive window if it expired.
- **Phone sharing needs packages.** The optional Arch packages are `python-aiohttp`, `python-pyopenssl`, `python-h11` and `qrencode`.

## Battery, ringing and replies

With an Android phone and KDE Connect, **Phone controls → More** also shows the phone's battery, rings it and sends your clipboard when you ask. Install `kdeconnect` and pair the phone there first.

## What it can't do

kuwai uses LocalSend or your browser for iPhone transfers. [Owly](https://github.com/t4t5/owly) can use AirDrop on Linux with compatible hardware. Most Intel cards in its test list need exclusive use of the radio, so the usual Wi-Fi connection drops during a transfer. An iPhone also keeps its messages and notifications to itself. [What each phone allows, with sources](../design/SHARING.md)
