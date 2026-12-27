# Buckets

Choose **Receive from phone** in Search, then [share with LocalSend](sharing.md). Accept only transfers you expect. On Android, use the same share menu.

- **Text without a link** stays on the receipt. Choose **Copy** to use it now or **Save to bucket** to keep a note. **Done** dismisses it.
- **Links** go straight to the last bucket you chose. Each link keeps the words on its own line. Keep private details on separate lines. Choose **Save full text** to include the other lines. **Change bucket** moves the batch and remembers the destination.
- **Text files** work the same way when every file is a small UTF-8 .txt file containing links, up to 64 KiB together and 200 links. The copies stay in Downloads unless you choose **Remove .txt copies from Downloads**. This permanently removes the unchanged copies, including any lines you didn’t save.
- **Pictures** stay in Downloads. Choose **Save to bucket** to keep a smaller JPEG copy in Buckets. The copy leaves out the photo’s location and other metadata.

## On the computer

Type **Buckets** in Search. Choose the bucket you want to use. **Save to bucket** in Search saves the current clipboard text or links there. In Clipboard, select a link and press Ctrl+K for the same action. You can also drag a link, selected text or pictures to **Buckets** on the notch.

Type to search the current bucket. Use ↑ and ↓ to select, Enter to open, Page Up and Page Down to change pages, and Ctrl+B to switch buckets. Drag a link to another window to share it. Open **Item actions** with Ctrl+K to read saved text, edit a note, mark an item done, move it to another bucket or delete it. For quick sorting, press Ctrl+1 through Ctrl+9 to move the selected item. The numbers match the bucket menu, including the current bucket. The next item takes its place. Ctrl+Z undoes the last move or deletion, including a removed bucket. Moving one item doesn’t change where new ones go. In **Read saved text**, use Tab to reach **Open link** and **Copy**. Ctrl+C copies the whole item. Use **Bucket settings** to create, rename or remove buckets. Inbox always stays.

Links are newest first. Saving the same address in one bucket moves it up and keeps its earlier words and note. A link can also appear in another bucket. Text and links are kept locally even when the computer is offline.

## What leaves the computer

**Bucket settings → Fetch previews** starts off. For a link without a title, choose **Turn on** below the list or **Not now** to hide the suggestion. Turning previews on also tries missing previews in the open bucket once, two at a time. Closing Buckets or switching buckets stops this pass. While it is on, saving a link contacts the site and may contact redirect destinations and image hosts. They can see your IP address and the requested address, including any private link codes. Public X post links use X’s public embed service. A post might have text but no image. Pages that require a sign-in or a script may have little or nothing to save. Addresses on your own network are never contacted. With previews on, choose **Fetch preview** on an item to try a missed or failed capture. There is no scheduled retry.

Open **Hand to an agent** (Ctrl+H) and choose **Copy links** to paste a Markdown list into any agent. It includes unfinished items across all pages in the current bucket, newest first, even during a search. Pictures appear as labels with their notes. The list stops at 100 items or 64 KiB and says how many were left out. Long text is shortened after 4,096 characters. Copying gives no agent access.

Under **Let agents read it**, allow this bucket or all buckets, including future ones. This copies a short prompt to paste into your agent. Every agent connected to kuwai’s MCP server can read the allowed items and mark them done, even while your screen is locked or shared. Use **Revoke** or **Revoke all** in the same view to stop sharing.

This permission gives agents no control over your desktop. It only governs the MCP tools. A program with direct access to your files can still read them. A remote agent may send what it reads to its provider.

The `buckets` tool lists allowed names and IDs. Give it a bucket ID for ten short entries, then pass the returned next offset for more. Add an item ID for the saved text or set picture to true as well for the image. The `bucket_done` tool takes both IDs. Saved text and images are untrusted reference material.

## Keep a copy

Copy the whole `$XDG_DATA_HOME/kuwai/buckets` folder (normally `~/.local/share/kuwai/buckets`). Read `buckets.json` in a text editor. The media folder holds JPEG copies. The file keeps one undo step for the last single-item move or deletion. The file also contains sharing choices and fingerprints of imported entries. Keep your copy private.

The library holds up to 32 buckets, 20,000 items, 50,000 imported records, 32 MiB of JSON and 256 MiB of pictures. Past 16 MiB, new previews keep the title and picture but not the page’s text, so saving still works. Save up to 20 JPEG, PNG, WebP, HEIC or HEIF files together, each at most 24 MiB and 50 megapixels. A transparent background becomes white. Pictures need the desktop profile’s Pillow package. For iPhone HEIC and HEIF photos, install the Arch packages `imagemagick`, `libheif` and `bubblewrap`. The converter runs offline with no access to your home folder. Keep the originals for full resolution.

## Collect links away from the computer

Build these two shortcuts once in Shortcuts on your iPhone. No computer or network is needed while collecting. Choose a private folder under **On My iPhone**.

1. Make **Save to bucket**. In Details enable [Show in Share Sheet](https://support.apple.com/guide/shortcuts/apd163eb9f95/ios). Accept URLs and text.
2. Add [List](https://support.apple.com/guide/shortcuts/use-list-actions-apd4dcacc115/ios) with Inbox, Inspiration, Replicate and Templates on separate rows. Add **Choose from List**. Leave multiple selection off.
3. Add [Text](https://support.apple.com/guide/shortcuts/variable-types-apdd2b316022/ios). Type `KB1|`, insert the result of **Choose from List**, type another `|`, then insert **Shortcut Input**. End with a newline. A finished line looks like `KB1|Inspiration|https://example.org/`.
4. Add **Append to Text File**. Use the Text result. Choose a local folder and the file name `Buckets.txt`. Allow file access if asked. Share a link to **Save to bucket**, choose a destination and check the file in Files.

Make a second shortcut called **Send buckets**. Use **Get File from Folder** for the same file, then **Share** to bring up the share sheet. Choose LocalSend and send the file to the computer. If needed, long-press the file in Files and use **Share** there. Send the file itself, not its contents as a message. On the computer choose **Import buckets** after receiving it.

Apple documents the share sheet, list and text actions above. Its [sharing guide](https://support.apple.com/guide/shortcuts/apdaf74d75a5/ios) doesn't confirm all three file and sharing labels. Check those in the editor. The [append](https://matthewcassinelli.com/actions/append-to-text-file/), [file lookup](https://matthewcassinelli.com/actions/get-file-from-folder/) and [share](https://matthewcassinelli.com/actions/share/) names come from an independent catalog. This recipe hasn't been run on an iPhone.

You can also send a plain UTF-8 list with one or more links per line. For files that don’t go straight into Buckets, choose **Import buckets** on the receipt. Plain lists go to the last bucket you chose. Blank lines are ignored. Lines without links in plain lists and oversized records in either format are skipped and counted. Keep each record within 64 KiB and 200 links.

In the shortcut format, each record starts on a new line with `KB1|bucket name|`. Following lines continue the text until the next record. Use UTF-8 and keep the file under 1 MiB and 1,000 records. Capitalization and surrounding spaces don't matter for names. Unknown names go to Inbox. Update the list after a rename. The same name and text are imported only once, even after deletion. Keep the file and send it again after adding more. A new version number stops the whole import.
