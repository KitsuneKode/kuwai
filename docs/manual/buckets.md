# Buckets

Choose **Receive from phone** in Search, then [share with LocalSend](sharing.md). Accept only transfers you expect. Each link becomes one item. **Change bucket** moves that batch and remembers the destination. Text without a link becomes a note. Choose **Save to bucket** for pictures. The originals stay in Downloads. On Android, use the same share menu.

## Collect links away from the computer

These two iPhone shortcuts are a recipe to try, building them once in Shortcuts. No computer or network is needed while collecting. Use **On My iPhone**, not a shared folder.

1. Make **Save to bucket**. In Details enable [Show in Share Sheet](https://support.apple.com/guide/shortcuts/apd163eb9f95/ios). Accept URLs and text.
2. Add [List](https://support.apple.com/guide/shortcuts/use-list-actions-apd4dcacc115/ios) with Inbox, Inspiration, Replicate and Templates on separate rows. Add **Choose from List**. Leave multiple selection off.
3. Add [Text](https://support.apple.com/guide/shortcuts/variable-types-apdd2b316022/ios). Type `KB1|`, insert the result of **Choose from List**, type another `|`, then insert **Shortcut Input**. End with a newline. A finished line looks like `KB1|Inspiration|https://example.org/`.
4. Add **Append to Text File**. Use the Text result. Choose a local folder and the file name `Buckets.txt`. Allow file access if asked. Share a link to **Save to bucket**, choose a destination and check the file in Files.

Make a second shortcut called **Send buckets**. Use **Get File from Folder** for the same file, then **Share** to bring up the share sheet. Choose LocalSend and send the file to the computer. If needed, long-press the file in Files and use **Share** there. Send the file itself, not its contents as a message. On the computer choose **Import buckets** after receiving it.

Apple documents the share sheet, list and text actions above. Its [sharing guide](https://support.apple.com/guide/shortcuts/apdaf74d75a5/ios) doesn't confirm all three file and sharing labels. Check those in the editor. The [append](https://matthewcassinelli.com/actions/append-to-text-file/) and [file lookup](https://matthewcassinelli.com/actions/get-file-from-folder/) names come from an independent catalog. This recipe hasn't been run on an iPhone.

Each record starts on a new line with `KB1|bucket name|`. Following lines continue the text until the next record. Use UTF-8 and keep the file under 1 MiB and 1,000 records. Capitalization and surrounding spaces don't matter for names. Unknown names go to Inbox. Update the list after a rename. The same name and text are imported only once, even after deletion. Keep the file and send it again after adding more. A new version number stops the whole import.
