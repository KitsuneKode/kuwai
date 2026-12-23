# Your other computers

If you already reach a computer over SSH, kuwai can open it in a terminal that survives a dropped connection, tell you when something there ends or needs you, and send files to it. Nothing is installed on the other computer, and nothing here listens for connections.

## See them

Open the launcher and type **Computers**. The same page is in System, under **Network**. It lists every `Host` in `~/.ssh/config` that has a name of its own, and says whether each one answers. kuwai only reads that file. A new computer needs three lines in it:

```
Host studio
    HostName studio.local
    User ada
```

Patterns such as `Host *`, code hosts such as GitHub, and anything inside a `Match` block are left out. A computer behind another one (`ProxyJump`) says **Through** and the name, because only the one in between can tell if it answers.

**Hide** takes a computer off the page, the launcher and the notch. Your SSH settings stay as they are, and it comes back from **hidden** at the bottom of the page.

## Work there

Press `Enter` on a computer, or type **Open studio** in the launcher. If its window is already open, that window comes to the front. Passwords, passphrases and new host keys are asked for by SSH itself, in the terminal. kuwai never sees them.

With `tmux` on the other computer, your work runs in a tmux session named `kuwai`. Close the laptop, change network or lose the train's Wi-Fi: the terminal says the connection dropped, comes back by itself, and shows the session where you left it. Without tmux you get a plain session, and the terminal says so.

If the other computer's host key changes while you are away, kuwai stops and says so. It never accepts a changed key for you.

## Know when it's done

While a session is open, or something you started there is still running, the notch tells you:

- when a command that ran longer than your **Finished commands** setting ends. The tick or cross needs tmux 3.7 or later and a shell that marks its commands; otherwise you get the name and the time, because the result is unknown.
- when a program there rings the terminal bell, which is how most agents and prompts ask for you
- when the connection drops, and when it could not come back within half an hour

A window you are looking at says nothing. Turn all of it off with **Finished commands** in Settings, under Island.

## Send a file

Drop files or folders on the notch and choose the computer. They go to `Downloads/kuwai` there, over the same SSH connection. A name that is taken gets a number; nothing is overwritten. If the transfer stops halfway, nothing half sent is kept.

If kuwai says the computer asks for a password, open it in a terminal first and send again: the file uses the connection you signed in to.

## From a terminal

```sh
kuwai computers                       # which ones, and whether they answer
kuwai computers open studio
kuwai computers send studio notes.pdf photos/
kuwai computers hide studio           # and: show studio
```

## Forget one, or stop using it

Close its terminal and end what runs there, and the connection closes with it. Remove the `Host` from `~/.ssh/config` to forget the computer. On the other computer, `tmux kill-session -t kuwai` ends the session and everything in it.
